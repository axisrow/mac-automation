-- Check read-income.applescript on two hand-made samples: sample-active-scripts.txt, the Active
-- Scripts page, and sample-terminal.txt, the Terminal with the positions of the menu buttons.
-- Copies of a sample are rewritten to collapse a block or a host, switch on a filter, add a page
-- or spoil an amount, and to show English labels, two scripts on one host, suffixes the sample
-- does not have and the texts of the game in either language. Every copy goes through the final
-- script with --snapshot or --page, so the check runs the same parser as a live read and touches
-- no application. The samples are made up; real captures of a game window stay out of the
-- repository.
-- Usage: osascript bitburner/test-read-income.applescript
-- The open page is recognised through --page on copies of sample-terminal.txt: by the menu item
-- that sits a few pixels further right, and by text typed in the Terminal.
property repoDir : ""
property passes : {}
property failures : {}

on run
	set repoDir to repoRoot()
	set baseLines to readLines(repoDir & "/bitburner/sample-active-scripts.txt")
	set cleanLines to withoutHost(baseLines, "home")
	set cleanLines to withoutLineWithText(cleanLines, ("└ bn1-four-income.js (8.00GB) [" & quote & "sigma-cosmetics" & quote & "]"))
	-- Amounts are those of the stored snapshot.
	set rowHarakiri to "{\"host\":\"harakiri-sushi\",\"script\":\"bn1-four-income.js\",\"args\":[\"harakiri-sushi\"],\"target\":\"harakiri-sushi\",\"amount\":\"$3.000m\"}"
	set rowFoodnstuff to "{\"host\":\"foodnstuff\",\"script\":\"bn1-four-income.js\",\"args\":[\"harakiri-sushi\"],\"target\":\"harakiri-sushi\",\"amount\":\"$500.000k\"}"
	set rowFoodnstuffHidden to "{\"host\":\"foodnstuff\",\"script\":\"bn1-four-income.js\",\"args\":[\"harakiri-sushi\"],\"target\":\"harakiri-sushi\",\"amount\":null}"
	set rowMoved to "{\"host\":\"harakiri-sushi\",\"script\":\"bn1-four-income.js\",\"args\":[\"harakiri-sushi\"],\"target\":\"harakiri-sushi\",\"amount\":\"$500.000k\"}"
	set sumBoth to "\"harakiri-sushi\":{\"instances\":2,\"visible_sum_approx\":\"$3.500m\"}"
	set sumBroken to "\"harakiri-sushi\":{\"instances\":2,\"visible_sum_approx\":null}"
	runCase("as stored", baseLines, {rowHarakiri, rowFoodnstuff, sumBoth, "\"collapsed_hosts\":[\"home\"]", "\"complete\":false", "collapsed block: sigma-cosmetics / bn1-four-income.js", "collapsed host: home"}, {})
	-- The game's counter row in the stored snapshot reads "$9.876m" and "($123.456 / sec)".
	runCase("production counter", baseLines, {"\"average_income_per_second\":\"$123.456\"", "\"production_since_last_augmentation\":\"$9.876m\""}, {"average_income_per_second\":null", "production_since_last_augmentation\":null"})
	runCase("all rows visible", cleanLines, {rowHarakiri, rowFoodnstuff, sumBoth, "\"collapsed_hosts\":[]", "\"complete\":true", "\"partial_reasons\":[]"}, {"\"complete\":false", "\"amount\":null"})
	runCase("hidden row", withoutBlockStats(cleanLines, "foodnstuff", "harakiri-sushi"), {rowHarakiri, rowFoodnstuffHidden, sumBroken, "\"complete\":false", "collapsed block: foodnstuff / bn1-four-income.js"}, {"\"$3.500m\"", "\"visible_sum_approx\":\"$3.000m\""})
	runCase("collapsed host", withoutHostContent(cleanLines, "hong-fang-tea"), {"\"collapsed_hosts\":[\"hong-fang-tea\"]", "\"complete\":false", "collapsed host: hong-fang-tea"}, {"\"host\":\"hong-fang-tea\""})
	runCase("filter on", setTextOfRole(cleanLines, "AXTextField", "harakiri"), {"\"complete\":false", "filter is active: harakiri"}, {"\"complete\":true"})
	runCase("next server page", replaceText(cleanLines, "1-5 of 5", "1-5 of 10", true), {"\"complete\":false", "another page: 1-5 of 10"}, {"\"complete\":true"})
	runCase("next script page", replaceText(cleanLines, "Displaying scripts 1-1 of 1", "Displaying scripts 1-1 of 2", true), {"\"complete\":false", "another page: Displaying scripts 1-1 of 2"}, {"\"complete\":true"})
	-- The game shows the page texts in Russian as well, with an en dash.
	set russianPages to replaceText(replaceText(cleanLines, "1-5 of 5", "1–5 из 5", true), "Displaying scripts 1-1 of 1", "Скрипты 1–1 из 1", false)
	runCase("russian pages all shown", russianPages, {sumBoth, "\"complete\":true", "\"partial_reasons\":[]"}, {"another page"})
	runCase("next server page in russian", replaceText(russianPages, "1–5 из 5", "1–5 из 10", true), {"\"complete\":false", "another page: 1–5 из 10"}, {"\"complete\":true"})
	runCase("next script page in russian", replaceText(russianPages, "Скрипты 1–1 из 1", "Скрипты 1–10 из 12", false), {"\"complete\":false", "another page: Скрипты 1–10 из 12"}, {"\"complete\":true"})
	runCase("unreadable amount", replaceText(cleanLines, "$500.000k", "$241.190zz", false), {sumBroken, "\"complete\":false", "unparseable amount: foodnstuff / bn1-four-income.js ($241.190zz)"}, {"\"$3.500m\""})
	-- Below: what the live page does not show yet, checked against copies of the stored snapshot.
	-- Labels as in the game source (WorkerScriptAccordion.tsx).
	set englishLines to replaceText(cleanLines, "└ Суммарная добыча в сети:", "└ Total online production:", false)
	set englishLines to replaceText(englishLines, "└ Суммарная добыча оффлайн:", "└ Total offline production:", false)
	runCase("english labels", englishLines, {rowHarakiri, rowFoodnstuff, sumBoth, "\"complete\":true"}, {})
	-- The game renders several scripts of a host as consecutive siblings, so the second block is moved.
	runCase("two scripts on one host", moveFirstBlock(cleanLines, "foodnstuff", "harakiri-sushi"), {rowHarakiri, rowMoved, sumBoth, "\"complete\":true"}, {"\"host\":\"foodnstuff\""})
	-- Suffixes and precision as in the game source (formatNumber.ts).
	runCase("suffixes Q and s", replaceText(replaceText(cleanLines, "$3.000m", "$1.000Q", false), "$500.000k", "$2.345s", false), {"\"amount\":\"$1.000Q\"", "\"amount\":\"$2.345s\"", "\"harakiri-sushi\":{\"instances\":2,\"visible_sum_approx\":\"$2.346s\"}", "\"complete\":true"}, {})
	runCase("suffixes S and o", replaceText(replaceText(cleanLines, "$3.000m", "$1.200S", false), "$500.000k", "$2.400o", false), {"\"visible_sum_approx\":\"$2.401o\"", "\"complete\":true"}, {})
	runCase("q and Q differ by case", replaceText(replaceText(cleanLines, "$3.000m", "$1.000q", false), "$500.000k", "$1.000Q", false), {"\"visible_sum_approx\":\"$1.001Q\"", "\"complete\":true"}, {"\"$2.000q\""})
	runCase("exponential form", replaceText(replaceText(cleanLines, "$3.000m", "$1.234e+33", false), "$500.000k", "$5.678e+33", false), {"\"visible_sum_approx\":\"$6.912e+33\"", "\"complete\":true"}, {})
	runCase("fewer decimals shown", replaceText(cleanLines, "$3.000m", "$3.0m", false), {"\"harakiri-sushi\":{\"instances\":2,\"visible_sum_approx\":\"$3.5m\"}", "\"complete\":true"}, {})
	-- The open page: the game marks its menu item with a border on the left (SidebarItem.tsx).
	set termLines to readLines(repoDir & "/bitburner/sample-terminal.txt")
	runPageCase("terminal page", termLines, {"\"menu_item\":\"Терминал\"", "\"scripts_page\":false", "\"typed\":\"\""}, {})
	runPageCase("scripts page open", baseLines, {"\"menu_item\":\"Активные скрипты\"", "\"scripts_page\":true"}, {})
	runPageCase("another open page", setXOfLine(setXOfLine(termLines, "Терминал", "1"), "Характеристики", "4"), {"\"menu_item\":\"Характеристики\""}, {"\"menu_item\":\"Терминал"})
	runPageCase("no item marked", setXOfLine(termLines, "Терминал", "1"), {"\"menu_item\":null"}, {"\"menu_item\":\"Терминал"})
	runPageCase("typed command", setTextOfRole(termLines, "AXTextField", "run this"), {"\"typed\":\"run this\"", "\"menu_item\":\"Терминал\""}, {})
	-- Collapsed hosts and blocks are opened by their headers; a header text can repeat on hosts.
	runPageCase("collapsed to open", baseLines, {"\"to_expand\":[{\"btnName\":\"home [||||||||||---]\",\"occurrence\":1},{\"btnName\":\"└ bn1-four-income.js (8.00GB) [\\\"sigma-cosmetics\\\"]\",\"occurrence\":1}]", "\"scripts_page\":true"}, {"\"occurrence\":2"})
	runPageCase("second block collapsed", withoutBlockStats(cleanLines, "foodnstuff", "harakiri-sushi"), {"\"to_expand\":[{\"btnName\":\"└ bn1-four-income.js (8.00GB) [\\\"harakiri-sushi\\\"]\",\"occurrence\":2}]", "\"scripts_page\":true"}, {"\"occurrence\":1", "sigma-cosmetics"})
	if (count of failures) is 0 then return "PASS: " & joined(passes, ", ")
	error ("FAIL: " & joined(failures, " | "))
end run

on runCase(caseName, ls, expectedList, forbiddenList)
	runCaseWith("--snapshot", caseName, ls, expectedList, forbiddenList)
end runCase

-- What readLive goes by on a stored copy.
on runPageCase(caseName, ls, expectedList, forbiddenList)
	runCaseWith("--page", caseName, ls, expectedList, forbiddenList)
end runCase

on runCaseWith(flagText, caseName, ls, expectedList, forbiddenList)
	set casePath to "/tmp/bitburner-test-" & caseName & ".txt"
	writeLines(casePath, ls)
	set json to do shell script ("osascript " & quoted form of (repoDir & "/bitburner/read-income.applescript") & " " & flagText & " " & quoted form of casePath)
	repeat with e in expectedList
		if json does not contain (e as text) then set end of failures to (caseName & ": missing " & (e as text))
	end repeat
	repeat with x in forbiddenList
		if json contains (x as text) then set end of failures to (caseName & ": unexpected " & (x as text))
	end repeat
	set end of passes to caseName
end runCase

-- Every helper returns a new list of lines and leaves the given one alone.

-- Drop a host together with its header and everything the server list holds for it.
on withoutHost(ls, host)
	return dropFrom(ls, lineIndexOfHost(ls, host), true)
end withoutHost

-- Keep the host header, drop its content: the host is then collapsed.
on withoutHostContent(ls, host)
	return dropFrom(ls, lineIndexOfHost(ls, host), false)
end withoutHostContent

on lineIndexOfHost(ls, host)
	repeat with i from 1 to count of ls
		if roleOf(item i of ls) is "AXButton" and textOf(item i of ls) starts with (host & " [") then return i
	end repeat
	error "host header not found in the snapshot: " & host
end lineIndexOfHost

on dropFrom(ls, hostIdx, dropHeader)
	-- A host's content follows its header at the same depth and ends at the next host header.
	set out to {}
	set inHost to false
	repeat with i from 1 to count of ls
		set aLine to item i of ls
		if i is hostIdx then
			set inHost to true
			if not dropHeader then set end of out to aLine
		else
			if inHost and isServerHeaderLine(aLine) then set inHost to false
			if not inHost then set end of out to aLine
		end if
	end repeat
	return out
end dropFrom

on isServerHeaderLine(aLine)
	if roleOf(aLine) is not "AXButton" then return false
	set t to textOf(aLine)
	if t does not contain " [" then return false
	if t does not contain "|" then return false
	return t ends with "]"
end isServerHeaderLine

-- A script header button at the given depth.
on isScriptHeaderLine(aLine, d)
	if depthOf(aLine) is not d then return false
	if roleOf(aLine) is not "AXButton" then return false
	return textOf(aLine) starts with "└ "
end isScriptHeaderLine

-- Keep a script's header, drop its stats group: the block is then collapsed and its amount hidden.
on withoutBlockStats(ls, host, target)
	set hostIdx to lineIndexOfHost(ls, host)
	set d to depthOf(item hostIdx of ls)
	set statsIdx to 0
	repeat with i from (hostIdx + 1) to count of ls
		if isScriptHeaderLine(item i of ls, d + 1) and textOf(item i of ls) contains (quote & target & quote) then
			set statsIdx to i + 1
			exit repeat
		end if
	end repeat
	if statsIdx is 0 then error "script header not found in the snapshot: " & host & " / " & target
	if not (depthOf(item statsIdx of ls) is (d + 1) and roleOf(item statsIdx of ls) is "AXGroup") then error "stats group not found in the snapshot: " & host & " / " & target
	set out to {}
	set inStats to false
	repeat with i from 1 to count of ls
		set aLine to item i of ls
		if i is statsIdx then
			set inStats to true
		else
			if inStats and depthOf(aLine) is less than or equal to (d + 1) then set inStats to false
			if not inStats then set end of out to aLine
		end if
	end repeat
	return out
end withoutBlockStats

-- Move the first script block of one host, header through kill button, after the first block of
-- another host: the list of the second host then holds two scripts, as the game renders them.
on moveFirstBlock(ls, fromHost, toHost)
	set {fs, fe} to firstBlockRange(ls, fromHost)
	set {ts, te} to firstBlockRange(ls, toHost)
	set block to items fs thru fe of ls
	set remaining to items 1 thru (fs - 1) of ls
	if fe < (count of ls) then set remaining to remaining & (items (fe + 1) thru -1 of ls)
	if te > fe then set te to te - (fe - fs + 1)
	set moved to (items 1 thru te of remaining) & block
	if te < (count of remaining) then set moved to moved & (items (te + 1) thru -1 of remaining)
	return moved
end moveFirstBlock

on firstBlockRange(ls, host)
	set hostIdx to lineIndexOfHost(ls, host)
	set d to depthOf(item hostIdx of ls)
	set firstIdx to 0
	repeat with i from (hostIdx + 1) to count of ls
		if depthOf(item i of ls) is d and isServerHeaderLine(item i of ls) then exit repeat
		if firstIdx is 0 and isScriptHeaderLine(item i of ls, d + 1) then set firstIdx to i
	end repeat
	if firstIdx is 0 then error "script header not found in the snapshot: " & host
	set lastIdx to firstIdx
	repeat with i from (firstIdx + 1) to count of ls
		set aLine to item i of ls
		if depthOf(aLine) is less than or equal to d then exit repeat
		if isScriptHeaderLine(aLine, d + 1) then exit repeat
		set lastIdx to i
	end repeat
	return {firstIdx, lastIdx}
end firstBlockRange

on withoutLineWithText(ls, wantedText)
	set out to {}
	repeat with aLine in ls
		if textOf(aLine) is not wantedText then set end of out to (aLine as text)
	end repeat
	return out
end withoutLineWithText

on replaceText(ls, oldText, newText, firstOnly)
	set out to {}
	set replaced to false
	repeat with aLine in ls
		if not replaced and textOf(aLine) is oldText then
			set end of out to (replaceField(aLine, newText))
			if firstOnly then set replaced to true
		else
			set end of out to (aLine as text)
		end if
	end repeat
	return out
end replaceText

on setTextOfRole(ls, wantedRole, newText)
	set out to {}
	set replaced to false
	repeat with aLine in ls
		if not replaced and roleOf(aLine) is wantedRole then
			set end of out to (replaceField(aLine, newText))
			set replaced to true
		else
			set end of out to (aLine as text)
		end if
	end repeat
	return out
end setTextOfRole

-- depth<TAB>role<TAB>ok<TAB>text: give a line another text.
on replaceField(aLine, newText)
	set fields to splitBy(aLine, tab)
	return ((item 1 of fields) & tab & (item 2 of fields) & tab & (item 3 of fields) & tab & newText)
end replaceField

-- Give the line with this text another x. Button lines of a snapshot with positions end in x and y.
on setXOfLine(ls, wantedText, newX)
	set out to {}
	repeat with aLine in ls
		if textOf(aLine) is wantedText then
			set fields to splitBy(aLine, tab)
			set end of out to (((item 1 of fields) & tab & (item 2 of fields) & tab & (item 3 of fields) & tab & (item 4 of fields) & tab & newX & tab & (item 6 of fields)) as text)
		else
			set end of out to (aLine as text)
		end if
	end repeat
	return out
end setXOfLine

on depthOf(aLine)
	return (item 1 of splitBy(aLine, tab)) as integer
end depthOf

on roleOf(aLine)
	return item 2 of splitBy(aLine, tab)
end roleOf

on textOf(aLine)
	return item 4 of splitBy(aLine, tab)
end textOf

on splitBy(t, separator)
	set AppleScript's text item delimiters to separator
	set p to text items of (t as text)
	set AppleScript's text item delimiters to ""
	return p
end splitBy

-- A snapshot saved by redirecting osascript's output ends with an empty line: it is skipped.
on readLines(path)
	set ls to {}
	repeat with aLine in splitBy((read POSIX file path as «class utf8»), linefeed)
		if (length of aLine) > 0 then set end of ls to (aLine as text)
	end repeat
	return ls
end readLines

on writeLines(path, ls)
	set f to open for access (POSIX file path) with write permission
	set eof f to 0
	write (joined(ls, linefeed)) to f as «class utf8»
	close access f
end writeLines

on joined(texts, separator)
	set AppleScript's text item delimiters to separator
	set t to texts as text
	set AppleScript's text item delimiters to ""
	return t
end joined

-- The root of the repository, found from where this script file lies: one folder up from its
-- bitburner folder. No path is written into the script.
on repoRoot()
	set parts to splitBy(POSIX path of (path to me), "/")
	return joined(items 1 thru ((count of parts) - 2) of parts, "/")
end repoRoot
