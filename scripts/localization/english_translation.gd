extends Translation
## Resolves canonical Czech presentation strings, including already formatted
## legacy/save entries. Game data and IDs always stay in their source language.

var entries: Dictionary = {}
var templates: Array[Dictionary] = []
var phrase_batches: Array[RegEx] = []
var word_character := RegEx.new()
var cache: Dictionary = {}
var format_tokens := RegEx.new()

func load_catalog(catalog: Dictionary) -> void:
	locale = "en"
	format_tokens.compile("%[-+0-9.*]*[sdif]|%%")
	for source: String in catalog:
		entries[source] = str(catalog[source])
	# UI frequently capitalizes the canonical plant/quest names. Preserve case
	# without changing format specifiers (e.g. %s must never become %S).
	for source: String in catalog:
		if format_tokens.search(source) == null and not entries.has(source.capitalize()):
			entries[source.capitalize()] = str(catalog[source]).capitalize()
		for upper: bool in [true, false]:
			var key := _case_literals(source, upper)
			if not entries.has(key):
				entries[key] = _case_literals(str(catalog[source]), upper)
	var literal_keys: Array[String] = []
	for source: String in entries:
		var tokens := format_tokens.search_all(source)
		if not tokens.is_empty():
			_add_template(source, str(entries[source]), tokens)
		elif not source.strip_edges().is_empty():
			literal_keys.append(source)
	literal_keys.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	var alternatives := PackedStringArray()
	word_character.compile("[\\p{L}\\p{N}_]")
	for source: String in literal_keys:
		if source.length() > 240: continue # Articles use exact/template lookup.
		# Boundaries belong in the regex: rejecting a match after search_all()
		# would consume valid text (e.g. the coin suffix ' M' inside ' MÁTA').
		var left := "(?<![\\p{L}\\p{N}_])" if _word(source.left(1)) else ""
		var right := "(?![\\p{L}\\p{N}_])" if _word(source.right(1)) else ""
		alternatives.append(left + _escape(source) + right)
		if alternatives.size() == 180:
			_add_phrase_batch(alternatives)
			alternatives.clear()
	if not alternatives.is_empty(): _add_phrase_batch(alternatives)
	templates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.weight > b.weight)
	cache.clear()

func _add_phrase_batch(alternatives: PackedStringArray) -> void:
	var regex := RegEx.new()
	if regex.compile("(?:" + "|".join(alternatives) + ")") == OK:
		phrase_batches.append(regex)

func _word(value: String) -> bool:
	return not value.is_empty() and word_character.search(value) != null

func _case_literals(value: String, upper: bool) -> String:
	var result := ""
	var cursor := 0
	for token: RegExMatch in format_tokens.search_all(value):
		var part := value.substr(cursor, token.get_start() - cursor)
		result += (part.to_upper() if upper else part.to_lower()) + token.get_string()
		cursor = token.get_end()
	var tail := value.substr(cursor)
	return result + (tail.to_upper() if upper else tail.to_lower())

func _escape(value: String) -> String:
	var result := ""
	for character in value:
		if character in "\\.^$|?*+()[]{}":
			result += "\\"
		result += character
	return result

func _add_template(source: String, target: String, tokens: Array[RegExMatch]) -> void:
	# Single-line status templates must not swallow a following order/status
	# line into %s. Authored multiline articles still allow multiline arguments.
	var pattern := "(?s)^" if source.contains("\n") else "^"
	var cursor := 0
	var hint := ""
	var groups := 0
	for token in tokens:
		var literal := source.substr(cursor, token.get_start() - cursor)
		if literal.length() > hint.length():
			hint = literal
		pattern += _escape(literal)
		var kind := token.get_string()
		if kind == "%%":
			pattern += "%"
		else:
			pattern += "(.*?)" if kind.ends_with("s") else "([-+ 0-9.,]+)"
			groups += 1
		cursor = token.get_end()
	var tail := source.substr(cursor)
	if tail.length() > hint.length():
		hint = tail
	# A template consisting only of placeholders would match arbitrary text.
	if hint.strip_edges().length() < 2:
		return
	pattern += _escape(tail) + "$"
	var regex := RegEx.new()
	if regex.compile(pattern) == OK:
		templates.append({"regex":regex, "target":target, "hint":hint, "weight":source.length() - groups * 2})

func _get_message(source: StringName, _context: StringName) -> StringName:
	return StringName(resolve(str(source)))

func resolve(source: String, depth := 0) -> String:
	# Source files may use CRLF on Windows; catalogs use portable LF.
	source = source.replace("\r\n", "\n")
	if entries.has(source):
		return str(entries[source])
	if cache.has(source):
		return str(cache[source])
	if depth >= 5 or source.length() > 16000:
		return source
	var result := source
	for template: Dictionary in templates:
		if not source.contains(str(template.hint)):
			continue
		var match_result: RegExMatch = template.regex.search(source)
		if match_result == null:
			continue
		var target := str(template.target)
		result = ""
		var cursor := 0
		var group := 1
		for token: RegExMatch in format_tokens.search_all(target):
			result += target.substr(cursor, token.get_start() - cursor)
			if token.get_string() == "%%":
				result += "%"
			else:
				var argument := match_result.get_string(group)
				result += resolve(argument, depth + 1) if token.get_string().ends_with("s") else argument
				group += 1
			cursor = token.get_end()
		result += target.substr(cursor)
		break
	if result == source:
		if source.contains("\n"):
			var lines := source.split("\n")
			for index in range(lines.size()):
				var line := lines[index]
				# Some action captions deliberately include the line separator.
				lines[index] = str(entries[line + "\n"]).trim_suffix("\n") if entries.has(line + "\n") else resolve(line, depth + 1)
			var joined := "\n".join(lines)
			if joined != source:
				if cache.size() >= 4096: cache.clear()
				cache[source] = joined
				return joined
		# Composed labels (joined lines, status chips, saved customer captions)
		# translate authored phrases in one pass, never translated output again.
		result = ""
		var cursor := 0
		var matches: Array[RegExMatch] = []
		for regex in phrase_batches:
			for phrase: RegExMatch in regex.search_all(source):
				matches.append(phrase)
		matches.sort_custom(func(a: RegExMatch, b: RegExMatch) -> bool: return a.get_start() < b.get_start() if a.get_start() != b.get_start() else a.get_end() > b.get_end())
		for phrase: RegExMatch in matches:
			if phrase.get_start() < cursor: continue
			result += source.substr(cursor, phrase.get_start() - cursor) + str(entries[phrase.get_string()])
			cursor = phrase.get_end()
		result += source.substr(cursor)
	if cache.size() >= 4096:
		cache.clear()
	cache[source] = result
	return result
