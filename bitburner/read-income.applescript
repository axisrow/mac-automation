-- List the script instances visible on Bitburner's Active Scripts page: run host, script,
-- script, arguments, target and accumulated online production, plus the visible sum per target.
-- Usage: osascript bitburner/read-income.applescript
--        osascript bitburner/read-income.applescript --save-snapshot FILE   also store what was read
--        osascript bitburner/read-income.applescript --snapshot FILE        parse a stored copy
--        osascript bitburner/read-income.applescript --page FILE            name the open page of a stored copy
-- If another page is open in the game, the Active Scripts page is opened by its menu item, and
-- the menu item that was open is pressed again afterwards: "switched_from" names it. Collapsed
-- hosts and script blocks are opened by pressing their headers. Nothing is typed into the game
-- and no save is touched.
-- The window is read by ax/read-window.applescript; this script decides what to press and parses.
-- Output is JSON. "complete" is false whenever something hides or breaks rows: a filter, another
-- page, a collapsed host or block, an unreadable value. "visible_sum_approx" is always the sum of
-- the visible instances only, rounded to the coarsest step its addends were shown with
-- ($5.587m has a step of $1000, $202.607k a step of $1).
-- "average_income_per_second" and "production_since_last_augmentation" are the game's own
-- counter, the row above the list of servers, read as shown. It covers every script since the
-- last installation of augmentations and is kept apart from the rows and their sums. A row whose
-- script's arguments are not known stays in "rows" with target null.
-- The source of this file is ASCII only. Text of the game's Russian interface is written as
-- \uXXXX escapes and turned into characters by fromEscapes(), so a copy of the file saved in
-- another encoding still compiles and gives the same result.
property pageRows : {}
property partialReasons : {}
property collapsedHosts : {}
-- Names of the menu items are given by handlers, see scriptsPageNames.
-- Suffixes of the game's number formatter, in steps of 1000; exponential form is used from 1e33.
property suffixes : {"", "k", "m", "b", "t", "q", "Q", "s", "S", "o", "n"}

on run argv
	set mode to "live"
	set filePath to ""
	repeat with a in argv
		set a to a as text
		if a is "--save-snapshot" or a is "--snapshot" or a is "--page" then
			set mode to a
		else if mode is not "live" and filePath is "" then
			set filePath to a
		end if
	end repeat
	if mode is not "live" and filePath is "" then error "usage: read-income.applescript [--save-snapshot FILE | --snapshot FILE | --page FILE]"
	if mode is "live" then return readLive()
	if mode is "--page" then return pageStateJson(treeFromSnapshot(readTextFile(absolutePath(filePath))))
	set snapshotText to ""
	if mode is "--save-snapshot" then
		set snapshotText to readLiveSnapshot({}, false)
		writeTextFile(snapshotText, absolutePath(filePath))
	else
		set snapshotText to readTextFile(absolutePath(filePath))
	end if
	return parsePage(treeFromSnapshot(snapshotText), "")
end run

-- A relative path is taken from the working directory of osascript.
on absolutePath(aPath)
	if aPath starts with "/" then return aPath
	return ((do shell script "pwd -P") as text) & "/" & aPath
end absolutePath

-- Both work in UTF-8 without the non-ASCII class syntax of AppleScript.
on readTextFile(aPath)
	return replaceIn(do shell script ("cat " & quoted form of aPath), return, linefeed)
end readTextFile

on writeTextFile(t, aPath)
	do shell script ("printf %s " & quoted form of t & " > " & quoted form of aPath)
end writeTextFile

-- Names of the menu items in both languages of the game.
on scriptsPageNames()
	return {fromEscapes("\\u0410\\u043a\\u0442\\u0438\\u0432\\u043d\\u044b\\u0435 \\u0441\\u043a\\u0440\\u0438\\u043f\\u0442\\u044b"), "Active Scripts"}
end scriptsPageNames

on terminalPageNames()
	return {fromEscapes("\\u0422\\u0435\\u0440\\u043c\\u0438\\u043d\\u0430\\u043b"), "Terminal"}
end terminalPageNames

-- The character the game puts before a script header.
on scriptMark()
	return fromEscapes("\\u2514 ")
end scriptMark

-- Labels of the online production row; the game of this repository runs in Russian.
on productionLabels()
	return {fromEscapes("\\u0421\\u0443\\u043c\\u043c\\u0430\\u0440\\u043d\\u0430\\u044f \\u0434\\u043e\\u0431\\u044b\\u0447\\u0430 \\u0432 \\u0441\\u0435\\u0442\\u0438"), "Total online production"}
end productionLabels

-- The reader, ax/read-window.applescript, found from where this script file lies: two folders
-- up from the file, then into ax. No path is written into the script.
on defaultReaderPath()
	set parts to splitBy(POSIX path of (path to me), "/")
	return (joined(items 1 thru ((count of parts) - 2) of parts, "/") & "/ax/read-window.applescript")
end defaultReaderPath

-- Reads the game window. pressTargets are the buttons to click first, each {btnName,
-- occurrence}; withGeometry asks for the positions of buttons, which tell the open page.
on readLiveSnapshot(pressTargets, withGeometry)
	set readerPath to system attribute "AX_READER"
	if readerPath is "" then set readerPath to defaultReaderPath()
	set cmdText to ("osascript " & quoted form of readerPath & " com.electron.bitburner --ax-flag --snapshot")
	if withGeometry then set cmdText to cmdText & " --geometry"
	repeat with tg in pressTargets
		set cmdText to cmdText & " --press " & quoted form of (btnName of tg)
		if (occurrence of tg) is not 1 then set cmdText to cmdText & " --nth " & (occurrence of tg as text)
	end repeat
	with timeout of 300 seconds
		set snapshotText to do shell script cmdText
	end timeout
	-- do shell script hands back carriage returns where the lines were broken.
	return replaceIn(snapshotText, return, linefeed)
end readLiveSnapshot

-- Reads wherever the game is. The open page is found by its menu: the active item is the one that
-- sits a few pixels further right than the other items. Another page is left by pressing the item
-- of the Active Scripts page, and returned to by pressing the item that was active.
on readLive()
	set firstTree to treeFromSnapshot(readLiveSnapshot({}, true))
	if (findServerList(firstTree)) is not missing value then return parsePage(expandCollapsed(firstTree), "")
	set openItem to activeSidebarItem(firstTree)
	if openItem is missing value then error "The open page is not marked in the game's menu, so there is no way back to it. Pages are not switched and nothing was pressed."
	set scriptsItem to firstButtonNamed(firstTree, scriptsPageNames())
	if scriptsItem is "" then error "The game's menu shows no Active Scripts item in the window; the menu may be collapsed. Nothing was pressed."
	if openItem is in terminalPageNames() and (unenteredText(firstTree)) is not "" then error "The Terminal has a command line that was not entered yet. Pages are not switched and nothing was pressed."
	set secondTree to expandCollapsed(treeFromSnapshot(readLiveSnapshot(oneTarget(scriptsItem), false)))
	set jsonText to ""
	set parseError to ""
	try
		set jsonText to parsePage(secondTree, openItem)
	on error msg
		set parseError to msg
	end try
	-- Whatever came of the reading, go back to the page that was open.
	set backItem to missing value
	try
		set backItem to activeSidebarItem(treeFromSnapshot(readLiveSnapshot(oneTarget(openItem), true)))
	on error msg
		error ("Could not get back to the page of the menu item " & openItem & ": " & msg & " The game is left on the Active Scripts page.")
	end try
	set backText to "no item"
	if backItem is not missing value then set backText to backItem
	if backItem is not openItem then error ("Could not get back to the page of the menu item " & openItem & ": the menu now marks " & backText & ".")
	if parseError is not "" then error (parseError & " The page that was open before was restored.")
	return jsonText
end readLive

-- Name of the first button with one of the names, in document order, or "".
on firstButtonNamed(tree, names)
	repeat with b in collectRoles(tree, {"AXButton"})
		if (axText of b) is in names then return axText of b
	end repeat
	return ""
end firstButtonNamed

-- The menu item of the open page, or missing value when none is marked. The game marks it with a
-- border on the left, so its button sits a few pixels further right than the other items of the
-- same menu. Only items of that menu count: they share the list and the depth of the Active
-- Scripts item.
on activeSidebarItem(tree)
	set refNode to missing value
	repeat with b in collectRoles(tree, {"AXButton"})
		if (axText of b) is in scriptsPageNames() then
			set refNode to contents of b
			exit repeat
		end if
	end repeat
	if refNode is missing value then return missing value
	if (axX of refNode) is missing value then return missing value
	set itemNodes to {}
	collectMenuItems(tree, refNode, itemNodes)
	set minX to -1
	repeat with n in itemNodes
		if (axX of n) is missing value then return missing value
		if minX is -1 or (axX of n) < minX then set minX to axX of n
	end repeat
	set shifted to {}
	repeat with n in itemNodes
		set dx to (axX of n) - minX
		if dx > 0 and dx is less than or equal to 12 then set end of shifted to (axText of n)
	end repeat
	if (count of shifted) is 1 then return item 1 of shifted
	return missing value
end activeSidebarItem

on collectMenuItems(node, refNode, itemNodes)
	if (axRole of node) is "AXButton" and (axListId of node) is (axListId of refNode) and (axDepth of node) is (axDepth of refNode) then set end of itemNodes to (contents of node)
	repeat with c in axChildren of node
		collectMenuItems(c, refNode, itemNodes)
	end repeat
end collectMenuItems

-- Text typed into the Terminal's command line and not entered yet.
on unenteredText(tree)
	repeat with tf in collectRoles(tree, {"AXTextField"})
		if (axText of tf) is not "" then return axText of tf
	end repeat
	return ""
end unenteredText

on oneTarget(btnName)
	return {{btnName:btnName, occurrence:1}}
end oneTarget

-- Opens what is collapsed by pressing the headers of the collapsed hosts and blocks, until
-- nothing collapsed is left or three passes are over. Returns the tree of the last reading.
on expandCollapsed(tree)
	repeat with attempt from 1 to 3
		set targetsToOpen to pressTargetsFor(collapsedHeaders(tree), collectRoles(tree, {"AXButton"}))
		if (count of targetsToOpen) is 0 then exit repeat
		set tree to treeFromSnapshot(readLiveSnapshot(targetsToOpen, false))
	end repeat
	return tree
end expandCollapsed

-- Headers of the collapsed hosts and blocks, in document order: a host header that is followed
-- by the next host header, a script header that is not followed by its stats group.
on collapsedHeaders(tree)
	set headers to {}
	set serverList to findServerList(tree)
	if serverList is missing value then return headers
	set kids to axChildren of serverList
	repeat with i from 1 to count of kids
		set child to item i of kids
		if (axRole of child) is "AXButton" and isServerHeader(axText of child) then
			if i is (count of kids) then
				set end of headers to (contents of child)
			else
				set nextNode to item (i + 1) of kids
				if (axRole of nextNode) is "AXButton" and isServerHeader(axText of nextNode) then set end of headers to (contents of child)
			end if
		else if (axRole of child) is "AXList" then
			collapsedBlockHeaders(child, headers)
		end if
	end repeat
	return headers
end collapsedHeaders

on collapsedBlockHeaders(listNode, headers)
	set kids to axChildren of listNode
	repeat with i from 1 to count of kids
		if isScriptHeader(item i of kids) then
			set hasStats to false
			repeat with j from (i + 1) to count of kids
				set nextNode to item j of kids
				if isScriptHeader(nextNode) then exit repeat
				if (axRole of nextNode) is "AXGroup" then
					set hasStats to true
					exit repeat
				end if
			end repeat
			if not hasStats then set end of headers to (contents of item i of kids)
		end if
	end repeat
end collapsedBlockHeaders

-- For every header the button to press: its name and, among the buttons with that name, which
-- one it is. Two hosts can run the same script with the same arguments, written alike.
on pressTargetsFor(headers, allButtons)
	set targets to {}
	considering case
		repeat with h in headers
			set seen to 0
			repeat with b in allButtons
				if (axOrder of b) < (axOrder of h) and (axText of b) is (axText of h) then set seen to seen + 1
			end repeat
			set end of targets to {btnName:(axText of h), occurrence:(seen + 1)}
		end repeat
	end considering
	return targets
end pressTargetsFor

-- For --page: what readLive goes by, on a stored copy.
on pageStateJson(tree)
	set itemJson to "null"
	set openItem to activeSidebarItem(tree)
	if openItem is not missing value then set itemJson to jsonString(openItem)
	set pageJson to "false"
	if (findServerList(tree)) is not missing value then set pageJson to "true"
	set openJson to {}
	repeat with tg in pressTargetsFor(collapsedHeaders(tree), collectRoles(tree, {"AXButton"}))
		set end of openJson to ("{\"btnName\":" & jsonString(btnName of tg) & ",\"occurrence\":" & (occurrence of tg as text) & "}")
	end repeat
	return "{\"menu_item\":" & itemJson & ",\"scripts_page\":" & pageJson & ",\"typed\":" & jsonString(unenteredText(tree)) & ",\"to_expand\":[" & joined(openJson, ",") & "]}"
end pageStateJson

-- Snapshot lines are depth<TAB>role<TAB>ok<TAB>text, in document order, followed by x and y for
-- buttons when the positions were read. axListId is the number of the nearest list around a
-- node, axOrder its place in the document.
on treeFromSnapshot(snapshotText)
	set root to {axRole:"root", axText:"", axOk:true, axChildren:{}, axDepth:-1, axListId:0, axX:missing value, axOrder:0}
	set stack to {root}
	set listCount to 0
	set orderCount to 0
	repeat with aLine in splitBy(snapshotText, linefeed)
		if (length of aLine) > 0 then
			set fields to splitBy(aLine as text, tab)
			set d to (item 1 of fields) as integer
			repeat while (count of stack) > 1
				if (axDepth of (item -1 of stack)) < d then exit repeat
				set stack to items 1 thru -2 of stack
			end repeat
			set topNode to item -1 of stack
			set listId to axListId of topNode
			if (item 2 of fields) is "AXList" then
				set listCount to listCount + 1
				set listId to listCount
			end if
			set orderCount to orderCount + 1
			set node to {axRole:(item 2 of fields), axText:unescapeText(item 4 of fields), axOk:((item 3 of fields) is "1"), axChildren:{}, axDepth:d, axListId:listId, axX:missing value, axOrder:orderCount}
			if (count of fields) is greater than or equal to 6 and (item 2 of fields) is "AXButton" then
				try
					set axX of node to (item 5 of fields) as integer
				end try
			end if
			set end of (axChildren of topNode) to node
			set end of stack to node
		end if
	end repeat
	return root
end treeFromSnapshot

on unescapeText(t)
	if t does not contain "\\" then return t
	set out to ""
	set escaped to false
	repeat with ch in characters of t
		set ch to ch as text
		if escaped then
			set escaped to false
			if ch is "t" then
				set out to out & tab
			else if ch is "n" then
				set out to out & linefeed
			else
				set out to out & ch
			end if
		else if ch is "\\" then
			set escaped to true
		else
			set out to out & ch
		end if
	end repeat
	return out
end unescapeText

-- switchedFromText is the menu item the game was moved away from, or "".
on parsePage(tree, switchedFromText)
	set pageRows to {}
	set partialReasons to {}
	set collapsedHosts to {}
	set serverList to findServerList(tree)
	if serverList is missing value then error "The Active Scripts page is not visible in the Bitburner window: no server list found. Open the page; rows are not expanded automatically."
	repeat with tf in collectRoles(tree, {"AXTextField"})
		if (axText of tf) is not "" then set end of partialReasons to "filter is active: " & (axText of tf)
	end repeat
	repeat with txtNode in collectRoles(tree, {"AXStaticText"})
		if hasMorePages(axText of txtNode) then set end of partialReasons to "another page: " & (axText of txtNode)
	end repeat
	walkServers(serverList)
	repeat with h in collapsedHosts
		set end of partialReasons to "collapsed host: " & (h as text)
	end repeat
	set counter to productionCounter(tree)
	if (total of counter) is "" or (perSecond of counter) is "" then set end of partialReasons to "production counter not found"
	return jsonFromRows(switchedFromText, counter)
end parsePage

-- The game's own counter, the row above the list of servers: what all scripts have produced
-- since the last installation of augmentations, and its average per second. The row is found
-- by its shape, so it works in either language of the game: three cells, the last one a rate in
-- brackets. It is read as shown and kept apart from the rows and their sums.
on productionCounter(tree)
	set counter to {total:"", perSecond:""}
	repeat with tbl in collectRoles(tree, {"AXTable"})
		repeat with aRow in axChildren of tbl
			if (axRole of aRow) is "AXRow" and (count of axChildren of aRow) is 3 then
				set cellsToRead to axChildren of aRow
				set rateText to cellText(item 3 of cellsToRead)
				if rateText starts with "(" and rateText ends with ")" and (moneyIn(rateText)) is not "" then
					set total of counter to cellText(item 2 of cellsToRead)
					set perSecond of counter to moneyIn(rateText)
					return counter
				end if
			end if
		end repeat
	end repeat
	return counter
end productionCounter

-- The amount in a text: from the dollar sign up to the first space or closing bracket.
on moneyIn(t)
	set startPos to offset of "$" in t
	if startPos is 0 then return ""
	set amountText to ""
	repeat with i from startPos to count of t
		set ch to character i of t
		if ch is " " or ch is ")" or ch is tab then exit repeat
		set amountText to amountText & ch
	end repeat
	return amountText
end moneyIn

-- Nodes with one of the roles, in document order.
on collectRoles(node, roles)
	set hits to {}
	if (axRole of node) is in roles then set end of hits to node
	repeat with c in axChildren of node
		set hits to hits & collectRoles(c, roles)
	end repeat
	return hits
end collectRoles

-- The server list is the list that directly holds header buttons such as "joesguns [|||---]".
on findServerList(tree)
	repeat with lst in collectRoles(tree, {"AXList"})
		repeat with c in axChildren of lst
			if (axRole of c) is "AXButton" and isServerHeader(axText of c) then return (contents of lst)
		end repeat
	end repeat
	return missing value
end findServerList

on isServerHeader(t)
	if t does not contain " [" then return false
	if t does not contain "|" then return false
	return t ends with "]"
end isServerHeader

on hostOf(t)
	return text 1 thru ((offset of " [" in t) - 1) of t
end hostOf

-- Server header, then that host's content in the same list, up to the next server header.
on walkServers(serverList)
	set currentHost to ""
	set hostCollapsed to true
	repeat with child in axChildren of serverList
		if (axRole of child) is "AXButton" and isServerHeader(axText of child) then
			if currentHost is not "" and hostCollapsed then set end of collapsedHosts to currentHost
			set currentHost to hostOf(axText of child)
			set hostCollapsed to true
		else if currentHost is not "" then
			set hostCollapsed to false
			if (axRole of child) is "AXList" then walkScriptList(child, currentHost)
		end if
	end repeat
	if currentHost is not "" and hostCollapsed then set end of collapsedHosts to currentHost
end walkServers

-- A script block runs from its header button to the next one: header, stats group, LOG, kill.
on walkScriptList(listNode, host)
	set headerNode to missing value
	set statsNode to missing value
	repeat with child in axChildren of listNode
		if isScriptHeader(child) then
			if headerNode is not missing value then emitRow(host, headerNode, statsNode)
			set headerNode to child
			set statsNode to missing value
		else if headerNode is not missing value and statsNode is missing value and (axRole of child) is "AXGroup" then
			set statsNode to child
		end if
	end repeat
	if headerNode is not missing value then emitRow(host, headerNode, statsNode)
end walkScriptList

on isScriptHeader(node)
	if (axRole of node) is not "AXButton" then return false
	return (axText of node) starts with scriptMark()
end isScriptHeader

on emitRow(host, headerNode, statsNode)
	set headerParts to parseHeader(axText of headerNode)
	set scriptName to name of headerParts
	set argsText to args of headerParts
	set amountText to ""
	if statsNode is missing value then
		set end of partialReasons to "collapsed block: " & host & " / " & scriptName
	else
		set argsRowText to statRow(statsNode, {"Args"})
		if argsRowText is not "" then set argsText to argsRowText
		set amountText to statRow(statsNode, productionLabels())
		if not isMoneyText(amountText) then
			set amountText to ""
			set end of partialReasons to "unreadable amount: " & host & " / " & scriptName
		end if
	end if
	set argList to parseArgs(argsText)
	set end of pageRows to {host:host, scriptName:scriptName, args:argList, target:targetOf(scriptName, argList), amount:amountText}
end emitRow

-- A script header, such as "[mark] bn1-four-income.js (14.40GB) [\"harakiri-sushi\"]", into name
-- and raw arguments; the mark is what scriptMark() gives.
on parseHeader(t)
	if t starts with scriptMark() then set t to text 3 thru -1 of t
	set nameText to t
	set argsText to ""
	set openPos to offset of " (" in t
	if openPos > 1 then
		set restText to text (openPos + 2) thru -1 of t
		set closePos to offset of ")" in restText
		if closePos is not 0 then
			set nameText to text 1 thru (openPos - 1) of t
			set argsText to text (closePos + 1) thru -1 of restText
		end if
	end if
	return {name:nameText, args:trim(argsText)}
end parseHeader

-- Stats are rows of two cells; the row is found by its label, its value is the second cell.
-- The value is "" when the block has no such row.
on statRow(statsNode, keys)
	repeat with aRow in axChildren of statsNode
		if (count of axChildren of aRow) is 2 then
			set labelText to cellText(item 1 of axChildren of aRow)
			repeat with k in keys
				if labelText contains (k as text) then return cellText(item 2 of axChildren of aRow)
			end repeat
		end if
	end repeat
	return ""
end statRow

-- Text of a cell. Its own text is read together with the row that holds it, so it is preferred
-- over the texts inside, which are read a moment later and can already belong to a new value.
on cellText(node)
	if (axText of node) is not "" then return axText of node
	return descendantText(node)
end cellText

on descendantText(node)
	set t to ""
	if (axRole of node) is in {"AXStaticText", "AXTextArea"} then set t to axText of node
	repeat with c in axChildren of node
		set t to t & descendantText(c)
	end repeat
	return t
end descendantText

on isMoneyText(t)
	return (t starts with "$") or (t starts with "-$")
end isMoneyText

-- ["harakiri-sushi"] into a list; anything else becomes a single item.
on parseArgs(argsText)
	set t to trim(argsText)
	if t is "" then return {}
	if t starts with "[" and t ends with "]" then
		if (length of t) is 2 then return {}
		set t to trim(text 2 thru -2 of t)
		if t is "" then return {}
		set itemsRaw to splitBy(t, ",")
		set argList to {}
		repeat with oneRaw in itemsRaw
			set one to trim(oneRaw as text)
			if (length of one) > 1 and one starts with quote and one ends with quote then set one to text 2 thru -2 of one
			set end of argList to one
		end repeat
		return argList
	end if
	return {t}
end parseArgs

-- The target is only known where the script's argument format is: bn1-four-income.js takes the
-- target as its first argument; bn1-food-income.js takes none and works on foodnstuff.
on targetOf(scriptName, argList)
	if scriptName is "bn1-four-income.js" and (count of argList) > 0 then return item 1 of argList
	if scriptName is "bn1-food-income.js" then return "foodnstuff"
	return missing value
end targetOf

-- "1-6 of 12", "Displaying scripts 1-10 of 12", and the same in Russian, "1-6 из 12",
-- "Scripts 1-10 из 12": true when the last page is not the one shown. The game shows the texts
-- in either language, with a hyphen or an en dash.
on hasMorePages(t)
	set partsA to {}
	if t contains " of " then set partsA to splitBy(t, " of ")
	if t contains (fromEscapes(" \\u0438\\u0437 ")) then set partsA to splitBy(t, fromEscapes(" \\u0438\\u0437 "))
	if (count of partsA) is not 2 then return false
	set rangeNumbers to numbersIn(item 1 of partsA)
	set totalText to trim(item 2 of partsA)
	if (count of rangeNumbers) is not 2 then return false
	if not isDigits(totalText) then return false
	return (item 2 of rangeNumbers) < (totalText as integer)
end hasMorePages

-- The numbers written with digits only in a text, in their order.
on numbersIn(t)
	set nums to {}
	set current to ""
	repeat with ch in characters of t
		set ch to ch as text
		if "0123456789" contains ch then
			set current to current & ch
		else
			if current is not "" then set end of nums to (current as integer)
			set current to ""
		end if
	end repeat
	if current is not "" then set end of nums to (current as integer)
	return nums
end numbersIn

on isDigits(t)
	if (length of t) is 0 then return false
	repeat with ch in characters of t
		if "0123456789" does not contain (ch as text) then return false
	end repeat
	return true
end isDigits

-- Suffixes matter by case: q is 1e15 and Q is 1e18, s is 1e21 and S is 1e24.
-- "$5.607m" into a dollar value, the unit and the number of decimals it was shown with, and
-- its suffix text. The value is only known to one digit of the last decimal shown, and that
-- number of decimals is a game setting.
on parseMoney(t)
	set sign to 1
	if t starts with "-" then
		set sign to -1
		set t to text 2 thru -1 of t
	end if
	if t does not start with "$" then return missing value
	set t to text 2 thru -1 of t
	set n to length of t
	set i to 1
	repeat while i is less than or equal to n
		if "0123456789.," does not contain (character i of t) then exit repeat
		set i to i + 1
	end repeat
	if i is 1 then return missing value
	set mantissaText to text 1 thru (i - 1) of t
	set suffix to text i thru -1 of t
	set v to numberFromText(mantissaText)
	if v is missing value then return missing value
	set digits to decimalsIn(mantissaText)
	if digits > 6 then return missing value
	set unit to 0
	considering case
		if suffix starts with "e+" then
			if isDigits(text 3 thru -1 of suffix) then set unit to 10 ^ ((text 3 thru -1 of suffix) as integer)
		else
			repeat with sIdx from 1 to count of suffixes
				if suffix is (item sIdx of suffixes) then
					set unit to 1000 ^ (sIdx - 1)
					exit repeat
				end if
			end repeat
		end if
	end considering
	if unit is 0 then return missing value
	return {value:sign * v * unit, unit:unit, digits:digits, suffixText:suffix}
end parseMoney

on decimalsIn(t)
	if t does not contain "." then return 0
	return length of (item -1 of splitBy(t, "."))
end decimalsIn

-- The precision an amount was shown with: one digit of its last decimal.
on stepOf(amount)
	return (unit of amount) / (10 ^ (digits of amount))
end stepOf

-- A number with the given count of decimals, built from an integer so nothing depends on locale.
on fmtN(x, digits)
	set scale to (10 ^ digits) as integer
	set q to round (x * scale)
	if digits is 0 then return (q as text)
	set fText to (q mod scale) as text
	repeat while (length of fText) < digits
		set fText to "0" & fText
	end repeat
	return ((q div scale) as text) & "." & fText
end fmtN

on sumText(total, coarsest)
	return "$" & fmtN(total / (unit of coarsest), digits of coarsest) & (suffixText of coarsest)
end sumText

on numberFromText(t)
	set t to replaceIn(t, ",", "")
	if t contains "." then
		set partsD to splitBy(t, ".")
		if (count of partsD) is not 2 then return missing value
		if not (isDigits(item 1 of partsD) and isDigits(item 2 of partsD)) then return missing value
		return ((item 1 of partsD) as integer) + (((item 2 of partsD) as integer) / (10 ^ (length of (item 2 of partsD))))
	end if
	if not isDigits(t) then return missing value
	return (t as integer) * 1.0
end numberFromText

on jsonFromRows(switchedFromText, counter)
	-- One record per target, in the order the targets first appear.
	set targetStats to {}
	repeat with aRow in pageRows
		if target of aRow is not missing value then
			set idx to 0
			repeat with j from 1 to count of targetStats
				if (name of item j of targetStats) is (target of aRow) then
					set idx to j
					exit repeat
				end if
			end repeat
			if idx is 0 then
				set end of targetStats to {name:(target of aRow), total:0.0, instances:0, coarsest:{unit:0, digits:0, suffixText:""}, broken:false}
				set idx to count of targetStats
			end if
			set instances of item idx of targetStats to ((instances of item idx of targetStats) + 1)
			set parsed to missing value
			if amount of aRow is not "" then set parsed to parseMoney(amount of aRow)
			if parsed is missing value then
				set broken of item idx of targetStats to true
				if amount of aRow is not "" then set end of partialReasons to "unparseable amount: " & (host of aRow) & " / " & (scriptName of aRow) & " (" & (amount of aRow) & ")"
			else
				set total of item idx of targetStats to ((total of item idx of targetStats) + (value of parsed))
				if stepOf(parsed) > stepOf(coarsest of item idx of targetStats) then set coarsest of item idx of targetStats to parsed
			end if
		end if
	end repeat
	set jsonRows to {}
	repeat with aRow in pageRows
		set tgtText to "null"
		if target of aRow is not missing value then set tgtText to jsonString(target of aRow)
		set amtText to "null"
		if amount of aRow is not "" then set amtText to jsonString(amount of aRow)
		set jsonArgs to {}
		repeat with a in args of aRow
			set end of jsonArgs to jsonString(a as text)
		end repeat
		set end of jsonRows to "{\"host\":" & jsonString(host of aRow) & ",\"script\":" & jsonString(scriptName of aRow) & ",\"args\":[" & joined(jsonArgs, ",") & "],\"target\":" & tgtText & ",\"amount\":" & amtText & "}"
	end repeat
	set jsonTargets to {}
	repeat with aTarget in targetStats
		set sumField to "null"
		if not (broken of aTarget) then set sumField to jsonString(sumText(total of aTarget, coarsest of aTarget))
		set end of jsonTargets to (jsonString(name of aTarget) & ":{" & "\"instances\":" & (instances of aTarget) & ",\"visible_sum_approx\":" & sumField & "}")
	end repeat
	set jsonCollapsed to {}
	repeat with h in collapsedHosts
		set end of jsonCollapsed to jsonString(h as text)
	end repeat
	set completeText to "true"
	if (count of partialReasons) > 0 then set completeText to "false"
	set switchedJson to "null"
	if switchedFromText is not "" then set switchedJson to jsonString(switchedFromText)
	set perSecondJson to "null"
	if (perSecond of counter) is not "" then set perSecondJson to jsonString(perSecond of counter)
	set counterTotalJson to "null"
	if (total of counter) is not "" then set counterTotalJson to jsonString(total of counter)
	set jsonReasons to {}
	repeat with r in partialReasons
		set end of jsonReasons to jsonString(r as text)
	end repeat
	return "{\"rows\":[" & joined(jsonRows, ",") & "],\"targets\":{" & joined(jsonTargets, ",") & "},\"collapsed_hosts\":[" & joined(jsonCollapsed, ",") & "],\"complete\":" & completeText & ",\"average_income_per_second\":" & perSecondJson & ",\"production_since_last_augmentation\":" & counterTotalJson & ",\"switched_from\":" & switchedJson & ",\"partial_reasons\":[" & joined(jsonReasons, ",") & "]}"
end jsonFromRows

on jsonString(t)
	set t to replaceIn(t, "\\", "\\\\")
	set t to replaceIn(t, quote, "\\\"")
	set t to replaceIn(t, linefeed, "\\n")
	set t to replaceIn(t, tab, "\\t")
	return quote & t & quote
end jsonString

on trim(t)
	set partsF to splitBy(t, " ")
	set startIdx to 1
	set endIdx to count of partsF
	repeat
		if startIdx > endIdx then exit repeat
		if item startIdx of partsF is not "" then exit repeat
		set startIdx to startIdx + 1
	end repeat
	repeat
		if endIdx < startIdx then exit repeat
		if item endIdx of partsF is not "" then exit repeat
		set endIdx to endIdx - 1
	end repeat
	if startIdx > endIdx then return ""
	return joined(items startIdx thru endIdx of partsF, " ")
end trim

-- Both leave AppleScript's text item delimiters at "".
on splitBy(t, separator)
	set AppleScript's text item delimiters to separator
	set p to text items of (t as text)
	set AppleScript's text item delimiters to ""
	return p
end splitBy

on replaceIn(t, fromText, toText)
	return joined(splitBy(t, fromText), toText)
end replaceIn

-- Text with \uXXXX escapes into the characters they stand for.
on fromEscapes(t)
	if t does not contain "\\u" then return t
	set outText to ""
	set i to 1
	set n to count of t
	repeat while i is less than or equal to n
		if i is less than or equal to (n - 5) and (character i of t) is "\\" and (character (i + 1) of t) is "u" then
			set outText to outText & (character id (hexNumber(text (i + 2) thru (i + 5) of t)))
			set i to i + 6
		else
			set outText to outText & (character i of t)
			set i to i + 1
		end if
	end repeat
	return outText
end fromEscapes

on hexNumber(hexText)
	set v to 0
	repeat with ch in characters of hexText
		set v to v * 16 + ((offset of (ch as text) in "0123456789abcdef") - 1)
	end repeat
	return v
end hexNumber

on joined(texts, separator)
	set AppleScript's text item delimiters to separator
	set t to texts as text
	set AppleScript's text item delimiters to ""
	return t
end joined
