# Native rewarded-ad bridge checks

Run `tools/test_rewarded_ads_bridge.ps1` with the repository's portable JDK 17.
The runner compiles the **actual production `RewardedWheelBridge.java`** together
with these small Android / Google SDK test doubles, then runs each scenario in
a fresh JVM. No fake classes enter the Android source set or exported game.

Callbacks and the main-thread clock are controlled by the tests. They exercise
consent gating, receipt handling, cancellation and obsolete callbacks without
an Android device, network or advertising account. This is **not** evidence that
a real UMP message renders or that an actual rewarded ad completes. The Android
build separately checks compilation against the real SDK; device testing is a
separate release gate.

Receipt checks also inject failed preference writes and removals, then permit
retries. They prove that an unpersisted earned receipt is retained across ad
dismissal and Activity replacement **within the same process**, is exposed to
the game only once durable, and is not discarded after failed acknowledgment.
They do not claim that RAM survives process death while the storage device is
still refusing every write.
