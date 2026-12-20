-- Read one window of a running application through Accessibility and print its element tree.
-- Usage: osascript ax/read-window.applescript <app name or bundle id> [exact window title] [--snapshot] [--geometry] [--press "<button name>" [--nth N]] [--ax-flag]
-- Read-only unless --press is given: no clicks by coordinates, no focus changes.
-- --ax-flag sets AXEnhancedUserInterface. Only Electron apps need it: Bitburner exposes no page
--   after a restart until the flag is set.
-- --snapshot prints one line per element instead of the tree: depth<TAB>role<TAB>ok<TAB>text.
--   Backslash, tab and linefeed inside text are written as \\, \t and \n.
-- --geometry adds the position to every button line of the snapshot: …text<TAB>x<TAB>y.
-- --press clicks the button with exactly this name, the first one unless --nth N picks another,
--   and then reads. Several --press are clicked in one pass, from the end of the document. The
--   caller makes sure what the name means in the window.
using terms from application "System Events"

	-- Set by run: button positions are read only when the snapshot is asked for them.
	property wantGeometry : false

	property spacePad : "                                                                                                    "
	on run argv
		set appId to ""
		set windowTitle to ""
		set wantFlag to false
		set wantSnapshot to false
		set pressTargets to {}
		set nameFollows to false
		set nthFollows to false
		repeat with a in argv
			set a to a as text
			if nameFollows then
				set end of pressTargets to {btnName:a, occurrence:1, seen:0}
				set nameFollows to false
			else if nthFollows then
				if (count of pressTargets) is 0 or (a as integer) is less than 1 then error "usage: read-window.applescript <app name or bundle id> [exact window title] [--snapshot] [--geometry] [--press \"<button name>\" [--nth N]] [--ax-flag]"
				set occurrence of item -1 of pressTargets to (a as integer)
				set nthFollows to false
			else if a is "--ax-flag" then
				set wantFlag to true
			else if a is "--snapshot" then
				set wantSnapshot to true
			else if a is "--geometry" then
				set wantGeometry to true
			else if a is "--press" then
				set nameFollows to true
			else if a is "--nth" then
				set nthFollows to true
			else if appId is "" then
				set appId to a
			else if windowTitle is "" then
				set windowTitle to a
			end if
		end repeat
		if nameFollows or nthFollows or appId is "" then error "usage: read-window.applescript <app name or bundle id> [exact window title] [--snapshot] [--geometry] [--press \"<button name>\" [--nth N]] [--ax-flag]"
		set proc to findProcess(appId)
		if wantFlag then enableAccessibilityFlag(proc)
		set win to findWindow(proc, windowTitle)
		if (count of pressTargets) is not 0 then
			set foundButtons to findButtons(win, pressTargets)
			-- From the end of the document: a press adds elements after its button, so the
			-- foundButtons before it keep their places.
			repeat with i from (count of foundButtons) to 1 by -1
				tell application "System Events" to click (item i of foundButtons)
				delay 0.3
			end repeat
			delay 1
		end if
		set tree to readTree(win)
		if wantSnapshot then return joined(snapshotLines(tree, 0, wantGeometry), linefeed)
		return joined(renderLines(tree, 0), linefeed)
	end run

	-- appId is a bundle id when it contains a dot, otherwise a process name.
	on findProcess(appId)
		tell application "System Events"
			if appId contains "." then
				set found to every application process whose bundle identifier is appId
			else
				set found to every application process whose name is appId
			end if
			if (count found) is not 1 then error ("Expected exactly one application process for \"" & appId & "\", found " & (count found) & ".")
			return item 1 of found
		end tell
	end findProcess

	-- windowTitle is "" for "the only standard window", otherwise an exact title.
	on findWindow(proc, windowTitle)
		tell application "System Events"
			if windowTitle is "" then
				set found to every window of proc whose subrole is "AXStandardWindow"
			else
				set found to every window of proc whose subrole is "AXStandardWindow" and name is windowTitle
			end if
			if (count found) is 1 then return item 1 of found
			-- Every error lists the standard windows. With a title, found holds only the matches,
			-- so all of them are asked for again.
			if windowTitle is not "" then set found to every window of proc whose subrole is "AXStandardWindow"
			set titles to {}
			repeat with w in found
				set end of titles to my inQuotes(my textOr(name of w, "(untitled)"))
			end repeat
			if windowTitle is "" then
				if (count found) is 0 then error ("No standard window is open in " & (name of proc) & ".")
				error (((count found) as text) & " standard windows are open in " & (name of proc) & "; pass the exact title of one. Windows: " & my joined(titles, ", "))
			end if
			error ("No standard window titled " & my inQuotes(windowTitle) & " in " & (name of proc) & ". Standard windows: " & my joined(titles, ", "))
		end tell
	end findWindow

	on enableAccessibilityFlag(proc)
		tell application "System Events"
			set flag to false
			try
				set flag to value of attribute "AXEnhancedUserInterface" of proc
			end try
			if flag is not true then
				set value of attribute "AXEnhancedUserInterface" of proc to true
				delay 2
			end if
		end tell
	end enableAccessibilityFlag

	-- One button for every target, in document order: the occurrence-th button with exactly the
	-- target's name. Every target has to be found, or nothing is pressed.
	on findButtons(e, targets)
		set hits to {}
		my findButtonsIn(e, targets, hits)
		repeat with tg in targets
			if (seen of tg) < (occurrence of tg) then error ("No button " & (occurrence of tg as text) & " with the name " & inQuotes(btnName of tg) & " in the window; nothing was pressed.")
		end repeat
		return hits
	end findButtons

	on findButtonsIn(e, targets, hits)
		if (count of hits) is (count of targets) then return
		tell application "System Events"
			try
				set recs to properties of every UI element of e
			on error
				-- One child that changed spoils the bulk read: read the children one by one.
				set recs to {}
				repeat with i from 1 to (count of UI elements of e)
					try
						set end of recs to properties of UI element i of e
					on error
						set end of recs to missing value
					end try
				end repeat
			end try
			considering case
				repeat with i from 1 to count of recs
					set r to item i of recs
					if r is not missing value then
						set rRole to my textOr(role of r, "")
						if rRole is "AXButton" then
							my noteButton(UI element i of e, my textOr(name of r, ""), targets, hits)
						else if my descendsIntoRole(rRole, true) then
							-- A reference is resolved when passed to a handler: keep it in a variable.
							set childRef to UI element i of e
							my findButtonsIn(childRef, targets, hits)
						end if
					end if
					if (count of hits) is (count of targets) then exit repeat
				end repeat
			end considering
		end tell
	end findButtonsIn

	-- Counts the button towards every target with its name, and keeps it when it is the
	-- occurrence the target wants.
	on noteButton(btnRef, rName, targets, hits)
		considering case
			repeat with tg in targets
				if (btnName of tg) is rName then
					set seen of tg to ((seen of tg) + 1)
					if (seen of tg) is (occurrence of tg) then set end of hits to btnRef
				end if
			end repeat
		end considering
	end noteButton

	-- {axRole, axText, axOk, axChildren}: one node per element, each element read once.
	-- Columns are not descended: they repeat the cells that rows already hold. A value that
	-- changes while it is being read gives axOk false instead of failing the whole read.
	on readTree(win)
		tell application "System Events"
			return my fillChildren(my nodeFromProperties(properties of win), win)
		end tell
	end readTree

	on fillChildren(node, e)
		tell application "System Events"
			try
				set childRecords to properties of every UI element of e
			on error
				return my childrenOneByOne(node, e)
			end try
			set kids to {}
			repeat with i from 1 to count of childRecords
				set child to my nodeFromProperties(item i of childRecords)
				if my descendsInto(child) then
					-- A reference expression is resolved when passed to a handler, so keep it in
					-- a variable: the call passes the variable and nothing is read outside try.
					set childRef to UI element i of e
					try
						set child to my fillChildren(child, childRef)
					on error
						set axOk of child to false
					end try
				else if wantGeometry and (axRole of child) is "AXButton" then
					set childRef to UI element i of e
					try
						set axPos of child to position of childRef
					end try
				end if
				set end of kids to child
			end repeat
			set axChildren of node to kids
			return node
		end tell
	end fillChildren

	-- Fallback when the bulk read of a container fails, usually because one child changed: its
	-- children are read one by one, and every container among them tries the bulk read again.
	on childrenOneByOne(node, e)
		tell application "System Events"
			set kidCount to 0
			try
				set kidCount to count of UI elements of e
			on error
				set axOk of node to false
				return node
			end try
			set kids to {}
			repeat with i from 1 to kidCount
				set child to {axRole:"", axText:"", axOk:false, axChildren:{}}
				try
					set child to my nodeFromProperties(properties of UI element i of e)
					if my descendsInto(child) then
						set childRef to UI element i of e
						set child to my fillChildren(child, childRef)
					end if
				end try
				set end of kids to child
			end repeat
			set axChildren of node to kids
			return node
		end tell
	end childrenOneByOne

	on nodeFromProperties(r)
		set nodeRole to ""
		try
			set nodeRole to role of r
		end try
		return {axRole:nodeRole, axText:textOf(r, nodeRole), axOk:true, axChildren:{}, axPos:missing value}
	end nodeFromProperties

	-- Groups, lists, tables and unnamed controls can hold text; a named control shows it as
	-- its own text, so reading its children would only repeat it.
	on descendsInto(node)
		return descendsIntoRole(axRole of node, (axText of node) is not "")
	end descendsInto

	on descendsIntoRole(rRole, hasText)
		if rRole is "AXColumn" then return false
		if rRole is in {"AXStaticText", "AXImage", "AXProgressIndicator", "AXSlider", "AXSeparator", "AXSplitter", "AXListMarker"} then return false
		if rRole is in {"AXButton", "AXTextField", "AXComboBox", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXDisclosureTriangle", "AXLink"} then return not hasText
		return true
	end descendsIntoRole

	-- The text an element shows: value for text, otherwise name, then value, then description.
	on textOf(r, nodeRole)
		set t to ""
		if nodeRole is in {"AXStaticText", "AXTextField", "AXTextArea", "AXComboBox"} then
			try
				set t to value of r
			end try
		end if
		if t is "" or t is missing value then
			try
				set t to name of r
			end try
		end if
		if (t is "" or t is missing value) and nodeRole is not "AXCheckBox" and nodeRole is not "AXRadioButton" then
			try
				set t to value of r
			end try
		end if
		if t is "" or t is missing value then
			try
				set t to description of r
			end try
		end if
		return textOr(t, "")
	end textOf

	-- Both return one line per element of the subtree, in document order.
	on renderLines(node, depth)
		set lineText to (text 1 thru (depth * 2 + 1) of spacePad) & (axRole of node)
		if (axText of node) is not "" then set lineText to lineText & " " & inQuotes(axText of node)
		if (axOk of node) is false then set lineText to lineText & " <unreadable>"
		if (axRole of node) is "AXColumn" then set lineText to lineText & " (column: not descended)"
		set lineList to {lineText & " kids=" & (count of axChildren of node)}
		repeat with c in axChildren of node
			set lineList to lineList & renderLines(c, depth + 1)
		end repeat
		return lineList
	end renderLines

	on snapshotLines(node, depth, withGeometry)
		set okText to "1"
		if (axOk of node) is false then set okText to "0"
		set aLine to ((depth as text) & tab & (axRole of node) & tab & okText & tab & escapeText(axText of node))
		if withGeometry and (axPos of node) is not missing value then
			set aLine to (aLine & tab & ((item 1 of (axPos of node)) as text) & tab & ((item 2 of (axPos of node)) as text))
		end if
		set lineList to {aLine}
		repeat with c in axChildren of node
			set lineList to lineList & snapshotLines(c, depth + 1, withGeometry)
		end repeat
		return lineList
	end snapshotLines

	on escapeText(t)
		set t to replaceIn(t, "\\", "\\\\")
		set t to replaceIn(t, tab, "\\t")
		set t to replaceIn(t, linefeed, "\\n")
		return t
	end escapeText

	-- Replaces every occurrence of one text inside another.
	on replaceIn(t, fromText, toText)
		set AppleScript's text item delimiters to fromText
		set parts to text items of t
		return joined(parts, toText)
	end replaceIn

	on textOr(v, fallback)
		if v is missing value then return fallback
		if class of v is text then return v
		return v as text
	end textOr

	on inQuotes(t)
		return quote & t & quote
	end inQuotes

	on joined(texts, separator)
		set AppleScript's text item delimiters to separator
		set t to texts as text
		set AppleScript's text item delimiters to ""
		return t
	end joined

end using terms from
