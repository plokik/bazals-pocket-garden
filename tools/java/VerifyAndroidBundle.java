import java.io.InputStream;
import java.nio.file.Path;
import java.security.CodeSigner;
import java.security.MessageDigest;
import java.security.cert.X509Certificate;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.HexFormat;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.jar.JarEntry;
import java.util.jar.JarFile;

/** Verifies the bytes and pinned leaf signer of every AAB payload entry.
 * Android upload certificates may legitimately be self-signed. Trust comes from
 * the externally supplied certificate fingerprint, not a public CA store.
 */
public final class VerifyAndroidBundle {
    private static boolean signingMetadata(String name) {
        String upper = name.toUpperCase(Locale.ROOT);
        return upper.equals("META-INF/MANIFEST.MF")
            || upper.matches("META-INF/[^/]+\\.(SF|RSA|DSA|EC)");
    }

    private static void verify(Path archive, String expected) throws Exception {
        if (!expected.matches("[0-9A-Fa-f]{64}")) {
            throw new IllegalArgumentException("Expected signer must be exactly 64 SHA-256 hex digits");
        }
        expected = expected.toUpperCase(Locale.ROOT);
        int payloadCount = 0;
        int metadataCount = 0;
        try (JarFile jar = new JarFile(archive.toFile(), true)) {
            List<JarEntry> entries = new ArrayList<>();
            Set<String> names = new HashSet<>();
            var enumeration = jar.entries();
            while (enumeration.hasMoreElements()) {
                JarEntry entry = enumeration.nextElement();
                if (!names.add(entry.getName())) {
                    throw new SecurityException("Duplicate archive entry: " + entry.getName());
                }
                entries.add(entry);
            }
            byte[] buffer = new byte[65536];
            for (JarEntry entry : entries) {
                if (entry.isDirectory()) continue;
                // Reading to EOF is required: JarFile verifies signed digests lazily.
                try (InputStream stream = jar.getInputStream(entry)) {
                    while (stream.read(buffer) != -1) { }
                }
                if (signingMetadata(entry.getName())) {
                    metadataCount++;
                    continue;
                }
                CodeSigner[] signers = entry.getCodeSigners();
                if (signers == null || signers.length == 0) {
                    throw new SecurityException("Unsigned payload entry: " + entry.getName());
                }
                if (signers.length != 1) {
                    throw new SecurityException("Unexpected number of payload signers: " + entry.getName());
                }
                var certificates = signers[0].getSignerCertPath().getCertificates();
                if (certificates.isEmpty() || !(certificates.get(0) instanceof X509Certificate leaf)) {
                    throw new SecurityException("Missing X.509 payload signer: " + entry.getName());
                }
                String actual = HexFormat.of().withUpperCase().formatHex(
                    MessageDigest.getInstance("SHA-256").digest(leaf.getEncoded()));
                if (!actual.equals(expected)) {
                    throw new SecurityException("Unexpected payload signer: " + entry.getName());
                }
                leaf.checkValidity();
                payloadCount++;
            }
        }
        if (payloadCount == 0) throw new SecurityException("Archive contains no signed payload entries");
        System.out.println("SIGNER_CERTIFICATE_SHA256=" + expected);
        System.out.println("AAB_SIGNED_PAYLOAD_ENTRIES=" + payloadCount);
        System.out.println("AAB_SIGNATURE_METADATA_ENTRIES=" + metadataCount);
        System.out.println("AAB_SIGNED_PAYLOAD_CHECK=PASSED");
    }

    public static void main(String[] args) {
        try {
            if (args.length != 2) throw new IllegalArgumentException("Usage: archive.aab expected-signer-sha256");
            verify(Path.of(args[0]), args[1]);
        } catch (Exception error) {
            // Stdout keeps expected negative cases readable in Windows PowerShell 5.
            System.out.println("AAB_SIGNED_PAYLOAD_CHECK=FAILED " + error.getClass().getSimpleName()
                + ": " + error.getMessage());
            System.exit(1);
        }
    }
}
