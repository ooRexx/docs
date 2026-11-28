#!/usr/bin/env rexx
/*----------------------------------------------------------------------------*/
/*                                                                            */
/* Copyright (c) 2026 Rexx Language Association. All rights reserved.         */
/*                                                                            */
/* This program and the accompanying materials are made available under       */
/* the terms of the Common Public License v1.0 which accompanies this         */
/* distribution. A copy is also available at the following address:           */
/* https://www.oorexx.org/license.html                                        */
/*                                                                            */
/* Redistribution and use in source and binary forms, with or                 */
/* without modification, are permitted provided that the following            */
/* conditions are met:                                                        */
/*                                                                            */
/* Redistributions of source code must retain the above copyright             */
/* notice, this list of conditions and the following disclaimer.              */
/* Redistributions in binary form must reproduce the above copyright          */
/* notice, this list of conditions and the following disclaimer in            */
/* the documentation and/or other materials provided with the distribution.   */
/*                                                                            */
/* Neither the name of Rexx Language Association nor the names                */
/* of its contributors may be used to endorse or promote products             */
/* derived from this software without specific prior written permission.      */
/*                                                                            */
/* THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS        */
/* "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT          */
/* LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS          */
/* FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT   */
/* OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,      */
/* SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED   */
/* TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA,        */
/* OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY     */
/* OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING    */
/* NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS         */
/* SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.               */
/*                                                                            */
/*----------------------------------------------------------------------------*/

--------------------------------------------------------------------------------
--
-- ascii2ebnf.rex -- Convert ASCII syntax diagrams to EBNF
--
-- Reads DocBook files that contain IBM-style ASCII syntax diagrams inside
-- <programlisting> elements, such as
--
--                                +-------------------+
--                                V                   |
--   >>-aListControl~addStyle(--"----+-ICON----------+-+--"--)-------><
--                                   +-SMALLICON-----+
--
-- and translates each diagram into a production in the W3C EBNF notation
-- read by ebnf2svg.rex, so that the diagram can be drawn as SVG.
--
-- The diagram is parsed as a two-dimensional grid:
--
--   >>- ... -><      main path (">" at the end of a row, and ">-" at the
--                    start of the next main row, continue it)
--   +-A-+            a choice: the item on the main path, and the items in
--   +-B-+            the stack below it (when the main path between the two
--                    "+" is empty, the choice is optional).  An item ABOVE
--                    the main path is the default.
--   +-sep--+         a repetition: the "V" marks where the return path
--   V      |         rejoins; a separator is written on the return path.
--   --item-+
--
-- Every character of the diagram must be accounted for by the parse: a
-- character that is not part of the structure that was recognised makes
-- the diagram fail, so a diagram that converts says exactly what the
-- ASCII says (nothing dropped, nothing invented).
--
-- Terminals and nonterminals: the first item of a diagram (the method or
-- keyword), tokens with punctuation ("(", ",", "=", quotes...), and words
-- in capitals are terminals; the other words are nonterminals.
--
-- The receiver of the first message is not drawn, as in rexxref:
-- "aListControl~addStyle(" is drawn "addStyle(".
--
-- A block that holds the template of an unwritten section ("+--type--+"
-- below an empty choice) is reported and left alone.
--
-- Usage:
--   [rexx] ascii2ebnf [--check|--ebnf|--apply] [--verbose] file.xml...
--
--   --check    report how many diagrams convert, and why the others do not
--              (the default)
--   --ebnf     write the EBNF of every diagram that converts, with a comment
--              that says where it comes from
--   --apply    replace every block whose diagrams all convert by one
--              <mediaobject> per diagram, and write the grammar of each
--              file.xml to images/file/file.ebnf; the productions are named
--              file_sectionid (file_sectionid_eq for an "x = y" form).
--              Then run ebnf2svg on each grammar to draw the SVG files.
--   --verbose  show every diagram that fails, with the reason
--
--------------------------------------------------------------------------------

  mode = "check"; verbose = .false; files = .array~new
  do w over arg(1)~makeArray(" ")
    select case w
      when "--check"   then mode = "check"
      when "--ebnf"    then mode = "ebnf"
      when "--apply"   then mode = "apply"
      when "--verbose" then verbose = .true
      otherwise files~append(w)
    end
  end
  if files~isEmpty then do
    say "usage: ascii2ebnf [--check|--ebnf|--apply] [--verbose] file.xml..."
    exit 1
  end

  total = 0; good = 0; reasons = .stringTable~new; replaced = 0
  do f over files
    names = .set~new
    base = filespec("name", f)
    if base~caselessEndsWith(".xml") then base = base~left(base~length - 4)
    base = base~lower
    productions = .array~new          -- for --apply: the grammar of the file
    edits = .array~new                -- for --apply: blocks to replace
    do blk over extractBlocks(f)
      parser = .DiagramBlock~new(blk["text"])
      allGood = .true
      images = .array~new
      do d over parser~diagrams
        total += 1
        if d~error == "" then call tryEbnf d
        if d~error == "" then do
          good += 1
          if blk["section"] \== "" then stem = base"_"blk["section"]
          else stem = base"_"d~methodName
          if d~isSetter then stem ||= "_eq"
          name = uniqueName(names, stem)
          if mode == "ebnf" then do
            say "/*" filespec("name", f)":"blk["line"] "*/"
            say name "::=" d~ebnfText
            say
          end
          productions~append(name "::=" d~ebnfText)
          images~append(.array~of(d~startRow, "D", name))
        end
        else do
          allGood = .false
          key = d~error~word(1)
          if reasons~hasIndex(key) then reasons[key] += 1
          else reasons[key] = 1
          if verbose, mode \== "ebnf" then do
            say "##" f":"blk["line"] "--" d~error
            say blk["text"]
            say
          end
        end
      end
      -- A block is replaced only when every diagram in it converts and it
      -- holds nothing else
      if allGood, \images~isEmpty then do
        e = .stringTable~new
        -- Lines of text in the block (a "Class::<xref .../>" heading, a
        -- "Form 1:") become paragraphs, in their place among the images
        do r over parser~textLines
          images~append(.array~of(r, "T", parser~textOf(r)))
        end
        images = images~sortWith(.RowComparator~new)
        e["start"] = blk["start"]; e["stop"] = blk["stop"]; e["images"] = images
        edits~append(e)
      end
    end
    if mode == "apply", \edits~isEmpty then do
      call applyEdits f, base, edits, productions
      replaced += edits~items
    end
  end
  if mode \== "ebnf" then do
    say "diagrams:" total", convert:" good", fail:" (total - good)
    do k over reasons~allIndexes~sort
      say "  "k~left(20) reasons[k]
    end
    if mode == "apply" then say "blocks replaced:" replaced
  end
  exit 0

-- Replace the blocks of a DocBook file by <mediaobject>s, and write the
-- grammar to images/base/base.ebnf, next to the file
::routine applyEdits
  use arg f, base, edits, productions
  s = .stream~new(f)
  text = s~charIn(1, s~chars)
  s~close
  if text~pos("0d0a"x) > 0 then nl = "0d0a"x; else nl = "0a"x
  -- From the last block to the first, so that offsets stay valid
  do i = edits~items to 1 by -1
    e = edits[i]
    mb = .mutableBuffer~new
    items = e["images"]
    i2 = 1
    do while i2 <= items~items
      it = items[i2]
      if mb~length > 0 then mb~append(nl, nl)
      if it[2] == "T" then do
        -- A run of text lines on consecutive rows is one paragraph
        para = .array~of(xmlText(it[3]))
        do while i2 < items~items
          nxt = items[i2 + 1]
          if nxt[2] \== "T" | nxt[1] \= it[1] + 1 then leave
          i2 += 1; it = nxt
          para~append(xmlText(it[3]))
        end
        mb~append("<para>", para~makeString("L", nl), "</para>")
      end
      else do
        mb~append("<mediaobject>", nl, "<imageobject>", nl)
        mb~append('<imagedata fileref="images/'base"/"it[3]'.svg" scale="55" />', nl)
        mb~append("</imageobject>", nl, "</mediaobject>")
      end
      i2 += 1
    end
    text = text~left(e["start"] - 1) || mb~string || text~substr(e["stop"])
  end
  call writeFile f, text
  dir = filespec("location", f)"images/"base
  call sysMkDir filespec("location", f)"images"
  call sysMkDir dir
  call writeFile dir"/"base".ebnf", productions~makeString("L", nl || nl) || nl
  return

-- A line of text from a block, as XML: a line with an <xref> was markup
-- outside the CDATA section and is kept as it is; any other was text
::routine xmlText
  use arg line
  line = line~strip
  if line~pos("<xref") > 0 then return line
  return line~changeStr("&", "&amp;")~changeStr("<", "&lt;")~changeStr(">", "&gt;")

-- Orders [row, kind, value] arrays by row
::class RowComparator
::method compare
  use arg a, b
  return a[1] - b[1]

::routine writeFile
  use arg name, text
  call sysFileDelete name
  s = .stream~new(name)
  s~open("write replace")
  s~charOut(text)
  s~close
  return

-- Build the EBNF of a diagram now, so that a structure EBNF cannot say
-- becomes the error of the diagram
::routine tryEbnf
  use arg d
  signal on syntax
  d~ebnfText = d~ebnf
  return
syntax:
  d~error = "unsupported:" condition("O")~message
  return

-- A production name that has not been used yet in this file
::routine uniqueName
  use arg names, name
  try = name; n = 1
  do while names~hasItem(try)
    n += 1; try = name || n
  end
  names~put(try)
  return try

-- The <programlisting> and <screen> blocks of a DocBook file that contain a
-- diagram.  Returns an array of string tables with "text" and "line".
::routine extractBlocks
  use arg file
  s = .stream~new(file)
  text = s~charIn(1, s~chars)
  s~close
  text = text~changeStr("0d0a"x, "0a"x)
  out = .array~new
  p = 1
  do forever
    p1 = text~pos("<programlisting", p)
    p2 = text~pos("<screen", p)
    if p1 = 0, p2 = 0 then leave
    if p1 = 0 then do; p = p2; tag = "screen"; end
    else if p2 = 0 then do; p = p1; tag = "programlisting"; end
    else if p1 < p2 then do; p = p1; tag = "programlisting"; end
    else do; p = p2; tag = "screen"; end
    after = text~substr(p + 1 + tag~length, 1)
    gt = text~pos(">", p)
    endTag = text~pos("</"tag">", gt)
    if after \== ">", after \== " ", after \== "0a"x then do
      p = gt; iterate                       -- <screenshot> and the like
    end
    if gt = 0 | endTag = 0 then leave
    body = text~substr(gt + 1, endTag - gt - 1)
    start = p
    stop = endTag + tag~length + 3
    p = endTag + 1
    if body~pos("<![CDATA[") > 0 then
      body = body~changeStr("<![CDATA[", "")~changeStr("]]>", "")
    else
      body = body~changeStr("&lt;", "<")~changeStr("&gt;", ">")~changeStr("&amp;", "&")
    if body~pos(">>-") = 0, body~pos(">>+") = 0 then iterate
    line = text~left(gt)~countStr("0a"x) + 1
    t = .stringTable~new
    t["text"] = body~strip("B", "0a"x)
    t["line"] = line
    t["start"] = start
    t["stop"] = stop
    -- The id of the section the block is in, as the stem of its names
    sec = text~left(start)~lastPos('<section id="')
    id = ""
    if sec > 0 then parse value text~substr(sec) with '<section id="' id '"'
    id = id~lower~translate("_", "-.")
    keep = ""
    do k = 1 to id~length
      if "abcdefghijklmnopqrstuvwxyz0123456789_"~pos(id[k]) > 0 then keep ||= id[k]
    end
    t["section"] = keep
    out~append(t)
  end
  return out

--------------------------------------------------------------------------------
-- The grid of characters of a block, with marks for the cells the parse
-- has accounted for.
--------------------------------------------------------------------------------
::class Grid
::attribute height get
::attribute width  get

::method init
  expose rows marks height width
  use arg lines
  -- One blank row above and below, one blank column on the left, so that
  -- neighbours of every cell can be looked at without bounds checks.
  rows = .array~new
  rows~append("")
  do l over lines
    rows~append(" "l~strip("T"))
  end
  rows~append("")
  height = rows~items
  width = 0
  do r over rows
    width = width~max(r~length)
  end
  width += 1
  marks = .array~new
  do i = 1 to height
    marks[i] = .mutableBuffer~new(" "~copies(width))
  end

::method at
  expose rows height
  use arg r, c
  if r < 1 | r > height | c < 1 then return " "
  return rows[r]~substr(c, 1)

::method mark
  expose marks
  use arg r, c
  marks[r]~replaceAt("x", c)

::method marked
  expose marks
  use arg r, c
  return marks[r]~substr(c, 1) == "x"

::method row
  expose rows
  use arg r
  return rows[r]

::method snapshot
  expose marks
  copy = .array~new
  do m over marks
    copy~append(m~string)
  end
  return copy

::method restore
  expose marks
  use arg copy
  do i = 1 to copy~items
    marks[i] = .mutableBuffer~new(copy[i])
  end

-- The first cell that is neither blank nor marked, or "" if none
::method unexplained
  expose rows marks height
  use arg skipRows
  do r = 1 to height
    if skipRows~hasIndex(r) then iterate
    row = rows[r]
    do c = 1 to row~length
      if row[c] \== " ", marks[r]~substr(c, 1) \== "x" then
        return "row" (r - 1) "column" (c - 1) "('"row[c]"')"
    end
  end
  return ""

--------------------------------------------------------------------------------
-- A block: one or more diagrams, and possibly lines of text (a heading
-- with an <xref>, for example).
--------------------------------------------------------------------------------
::class DiagramBlock
::attribute diagrams get
::attribute textLines get

-- The text of a row of the block
::method textOf
  expose g
  use arg r
  return g~row(r)~substr(2)

::method init
  expose diagrams textLines g
  use arg text
  lines = text~makeArray("0a"x)
  g = .Grid~new(lines)
  diagrams = .array~new
  textLines = .set~new
  -- Text lines: an <xref>, or no structure characters at all
  do r = 2 to g~height - 1
    l = g~row(r)
    if l~pos("<xref") > 0 | (l~verify("-+|", "M") = 0 & l~strip \== "") then
      textLines~put(r)
  end
  current = .nil
  do r = 2 to g~height - 1
    if textLines~hasIndex(r) then iterate
    l = g~row(r)
    s = l~verify(" ")
    if s = 0 then iterate
    if l~substr(s, 3) == ">>-" | l~substr(s, 3) == ">>+" then do
      current = .Diagram~new(g)
      diagrams~append(current)
      current~addSegment(r, s, 2)
    end
    else if l~substr(s, 2) == ">-" | l~substr(s, 2) == ">+" then do
      if current == .nil then do
        current = .Diagram~new(g)
        diagrams~append(current)
        current~error = "continuation without a start"
      end
      else
        current~addSegment(r, s, 1)
    end
  end
  -- The template of an unwritten section ("+--type--+" below an empty
  -- choice, and "xx" as the text) is not a diagram of anything
  if text~pos("+--type--+") > 0 then do
    do d over diagrams
      d~error = "template: placeholder diagram (+--type--+) of an unwritten section"
    end
    return
  end
  -- Every character not accounted for by some diagram is an error; it is
  -- blamed on the last diagram (or on all of them if there is one).
  if diagrams~isEmpty then return
  left = g~unexplained(textLines)
  if left \== "" then do
    do d over diagrams
      if d~error == "" then d~error = "unexplained character at" left
    end
  end

--------------------------------------------------------------------------------
-- A diagram: a sequence of main rows (segments).
--------------------------------------------------------------------------------
::class Diagram
::attribute error
::attribute ebnfText
::attribute items get

::method init
  expose g error items first
  use arg g
  error = ""
  items = .array~new
  first = .true

::attribute startRow get

::method addSegment
  expose g error items startRow
  use arg r, s, markerLength
  if var("startRow") = 0 then startRow = r
  if error \== "" then return
  do i = 0 to markerLength - 1
    g~mark(r, s + i)
  end
  a = s + markerLength
  l = g~row(r)~strip("T")
  b = l~length
  if l~right(2) == "><" then do
    g~mark(r, b - 1); g~mark(r, b); b -= 2
  end
  else if l~right(1) == ">" then do
    g~mark(r, b); b -= 1
  end
  else do
    error = "no end of the main path on row" (r - 1)
    return
  end
  p = .Parser~new(g, self)
  seq = p~seq(r, a, b, 0)
  if seq == .nil then do
    error = p~error
    return
  end
  do it over seq
    items~append(it)
  end

-- Called by the parser for every token, so that the first one is a terminal
::method isFirst
  expose first
  f = first
  first = .false
  return f

::method methodName
  expose items
  name = ""
  do it over items
    if it~isA(.Term) then do
      name = it~text
      leave
    end
  end
  name = name~strip("T", "(")
  if name~lastPos("~") > 0 then name = name~substr(name~lastPos("~") + 1)
  name = name~lower~space(0)
  keep = "abcdefghijklmnopqrstuvwxyz0123456789_"
  out = ""
  do i = 1 to name~length
    if keep~pos(name[i]) > 0 then out ||= name[i]
  end
  if out == "" then out = "diagram"
  return out

-- A setter: name, "=", value
::method isSetter
  expose items
  if items~items < 2 then return .false
  if \items[2]~isA(.Term) then return .false
  return items[2]~text == "="

::method ebnf
  expose items
  return seqEbnf(items)

--------------------------------------------------------------------------------
-- The parser proper
--------------------------------------------------------------------------------
::class Parser
::attribute error get

::method init
  expose g diagram error
  use arg g, diagram
  error = ""

::method fail
  expose error
  use arg msg
  if error == "" then error = msg
  return .nil

-- The items on row r between columns a and b
::method seq
  expose g diagram
  use arg r, a, b, skipLoop
  items = .array~new
  c = a
  do while c <= b
    ch = g~at(r, c)
    if g~at(r - 1, c) == "V", c \= skipLoop, \g~marked(r - 1, c) then do
      res = self~loop(r, c, b)
      if res == .nil then return .nil
      items~append(res[1]); c = res[2] + 1
      iterate
    end
    if ch == "-" then do
      g~mark(r, c); c += 1; iterate
    end
    -- "- -1": a blank before a negative number, so that its sign does not
    -- read as part of the path
    if ch == " ", g~at(r, c + 1) == "-", "0123456789"~pos(g~at(r, c + 2)) > 0 then do
      g~mark(r, c + 1)
      t = "-"; c += 2
      do while "0123456789."~pos(g~at(r, c)) > 0, c <= b
        t ||= g~at(r, c); g~mark(r, c); c += 1
      end
      items~append(.Term~new(t))
      iterate
    end
    -- "-txt- -id-": a blank between two dashes, for words that are written
    -- separated by blanks; it is part of the path
    if ch == " ", g~at(r, c - 1) == "-", g~at(r, c + 1) == "-" then do
      g~mark(r, c); c += 1; iterate
    end
    if ch == " " then return self~fail("gap in the path at row" (r - 1) "column" (c - 1))
    if ch == "+" then do
      res = self~group(r, c, b)
      if res == .nil then return .nil
      items~append(res[1]); c = res[2] + 1
      iterate
    end
    -- A token runs to the next "-" or "+"; it may have single blanks
    -- inside it, as in "set_text(text)" or "new(min, max)".  A quoted
    -- string is read whole, so that a "+" or "-" inside it is text.
    t = ""
    if ch == '"' | ch == "'" then do
      e = c + 1
      do while g~at(r, e) \== ch & e <= b
        e += 1
      end
      inside = ""
      if e <= b then inside = g~row(r)~substr(c + 1, e - c - 1)
      if e <= b, inside~pos("--") = 0, inside~pos("-+") = 0, inside~pos("+-") = 0 then do
        do k = c to e
          t ||= g~at(r, k); g~mark(r, k)
        end
        c = e + 1
      end
    end
    do while c <= b
      ch = g~at(r, c)
      if ch == " " then do
        e = c
        do while g~at(r, e) == " " & e <= b
          e += 1
        end
        if "-+"~pos(g~at(r, e)) > 0 | e > b then leave
      end
      else if "-+"~pos(ch) > 0 then leave
      t ||= ch; g~mark(r, c); c += 1
    end
    do tok over lexToken(t, diagram)
      items~append(tok)
    end
  end
  return items

-- The column extent of "+", "|" and "'" above (dir = -1) or below (dir = 1)
-- a cell, ignoring cells already accounted for
::method extent
  expose g
  use arg r, c, dir
  s = ""
  k = r + dir
  do while "+|'"~pos(g~at(k, c)) > 0, \g~marked(k, c)
    s ||= g~at(k, c); k += dir
  end
  return s

-- A choice whose left "+" is at row r, column c1
::method group
  expose g
  use arg r, c1, b
  below = self~extent(r, c1, 1)
  above = self~extent(r, c1, -1)
  c2 = 0
  do c = c1 + 1 to b
    if g~at(r, c) == "+" then
      if self~extent(r, c, 1) == below, self~extent(r, c, -1) == above then do
        c2 = c; leave
      end
  end
  if c2 = 0 then return self~fail("unclosed choice at row" (r - 1) "column" (c1 - 1))
  g~mark(r, c1); g~mark(r, c2)
  ch = .Choice~new
  main = self~seq(r, c1 + 1, c2 - 1, 0)
  if main == .nil then return .nil
  ch~main = main
  do dir over 1, -1
    if dir = 1 then ext = below; else ext = above
    do i = 1 to ext~length
      k = r + i * dir
      g~mark(k, c1); g~mark(k, c2)
      if ext[i] == "|" then iterate
      alt = self~seq(k, c1 + 1, c2 - 1, 0)
      if alt == .nil then return .nil
      if dir = 1 then ch~below~append(alt); else ch~above~append(alt)
    end
  end
  if ch~main~isEmpty, ch~below~isEmpty, ch~above~isEmpty then
    return self~fail("empty choice at row" (r - 1) "column" (c1 - 1))
  return .array~of(ch, c2)

-- A repetition whose "V" is above row r, column c1
::method loop
  expose g
  use arg r, c1, b
  g~mark(r - 1, c1)
  k = r - 2
  do while g~at(k, c1) == "|"
    g~mark(k, c1); k -= 1
  end
  if g~at(k, c1) \== "+" then return self~fail("repetition without a top at row" (r - 1) "column" (c1 - 1))
  top = k
  g~mark(top, c1)
  c2 = 0
  do c = c1 + 1 to g~width
    ch = g~at(top, c)
    if ch == " " then leave
    if ch == "+" then do
      ok = g~at(r, c) == "+"
      do k = top + 1 to r - 1 while ok
        ok = g~at(k, c) == "|"
      end
      if ok then do; c2 = c; leave; end
    end
  end
  if c2 = 0 | c2 > b then return self~fail("unclosed repetition at row" (r - 1) "column" (c1 - 1))
  do k = top to r - 1
    g~mark(k, c2)
  end
  sep = self~seq(top, c1 + 1, c2 - 1, 0)
  if sep == .nil then return .nil
  -- The body ends before the right "+" or, when the body is a choice whose
  -- right "+" is the end of the repetition too, on it.
  snap = g~snapshot
  saved = self~error
  body = self~seq(r, c1, c2 - 1, c1)
  if body == .nil then do
    g~restore(snap)
    self~resetError(saved)
    body = self~seq(r, c1, c2, c1)
    if body == .nil then return .nil
  end
  else
    g~mark(r, c2)
  return .array~of(.Loop~new(body, sep), c2)

::method resetError
  expose error
  use arg error

-- Split the text of a token into terminals and nonterminals.  A name
-- followed by "(" is a terminal with the "(" ("create(", like the method
-- names of rexxref); the first name of a diagram is a terminal; a quoted
-- string, a number, a word in capitals and every punctuation character are
-- terminals; other names are nonterminals.
::routine lexToken
  use arg t, diagram
  out = .array~new
  nameChars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.~!?"
  i = 1
  do while i <= t~length
    ch = t[i]
    if ch == " " then do; i += 1; iterate; end
    if ch == '"' | ch == "'" then do
      j = t~pos(ch, i + 1)
      if j = 0 then j = t~length
      dummy = diagram~isFirst              -- a quoted string can be the first item
      out~append(.Term~new(t~substr(i, j - i + 1)))
      i = j + 1
      iterate
    end
    if nameChars~pos(ch) = 0 then do
      out~append(.Term~new(ch)); i += 1
      iterate
    end
    j = t~verify(nameChars, "N", i)
    if j = 0 then j = t~length + 1
    name = t~substr(i, j - i)
    i = j
    first = diagram~isFirst
    if first, name~lastPos("~") > 0 then name = name~substr(name~lastPos("~") + 1)
    if t~substr(i, 1) == "(" then do
      out~append(.Term~new(name"(")); i += 1
    end
    else if first then out~append(.Term~new(name))
    -- The receiver of the first message is not drawn, as in rexxref:
    -- "aListControl~addStyle(" is drawn "addStyle("
    else if name~verify("0123456789") = 0 then out~append(.Term~new(name))
    else if name~verify("abcdefghijklmnopqrstuvwxyz", "M") = 0 then out~append(.Term~new(name))
    else if name~verify("~.!?", "M") > 0 then out~append(.Term~new(name))
    else out~append(.NonTerm~new(name))
  end
  return out

--------------------------------------------------------------------------------
-- The tree, and its EBNF
--------------------------------------------------------------------------------
::class Term
::attribute text get
::method init
  expose text
  use arg text
::method ebnf
  expose text
  if text~pos("'") > 0 then return '"'text'"'
  return "'"text"'"
::method isAtom
  return .true

::class NonTerm
::attribute text get
::method init
  expose text
  use arg text
::method ebnf
  expose text
  return text
::method isAtom
  return .true

::class Choice
::attribute main
::attribute above get
::attribute below get
::method init
  expose above below main
  above = .array~new; below = .array~new; main = .array~new
::method isAtom
  return .false
::method isOptional
  expose main above
  return main~isEmpty & above~isEmpty
::method alternatives
  expose below
  alts = .array~new
  do a over below
    alts~append(seqEbnf(a))
  end
  return alts~makeString("L", " | ")
::method ebnf
  expose above below main
  if above~items > 1 then raise syntax 93.900 array("two defaults")
  if above~items = 1 then do
    if \main~isEmpty then raise syntax 93.900 array("a default and a required item")
    d = above[1]
    if d~items = 1, d[1]~isAtom then dflt = "$"d[1]~ebnf
    else dflt = "$( "seqEbnf(d)" )"
    if below~isEmpty then return "(" dflt "| )"
    return "(" dflt "|" self~alternatives ")"
  end
  if main~isEmpty then do
    if below~items = 1 then do
      a = below[1]
      if a~items = 1, a[1]~isAtom then return a[1]~ebnf"?"
      -- An optional repetition without separator: zero or more
      if a~items = 1, a[1]~isA(.Loop), a[1]~sep~isEmpty then do
        x = a[1]~ebnf
        return x~left(x~length - 1)"*"
      end
      return "(" seqEbnf(a) ")?"
    end
    return "(" self~alternatives ")?"
  end
  if below~isEmpty then return seqEbnf(main)
  return "(" seqEbnf(main) "|" self~alternatives ")"

::class Loop
::attribute body get
::attribute sep get
::method init
  expose body sep
  use arg body, sep
::method isAtom
  return .false
::method ebnf
  expose body sep
  -- A repetition of an optional choice: zero or more
  if body~items = 1, body[1]~isA(.Choice), body[1]~isOptional then do
    x = "(" body[1]~alternatives ")"
    if sep~isEmpty then return x"*"
    return "(" x "(" seqEbnf(sep) x ")* )?"
  end
  if body~items = 1, body[1]~isAtom then x = body[1]~ebnf
  else if body~items = 1, body[1]~isA(.Choice), body[1]~below~items > 0 then x = body[1]~ebnf
  else x = "(" seqEbnf(body) ")"
  if sep~isEmpty then return x"+"
  return x "(" seqEbnf(sep) x ")*"

::routine seqEbnf
  use arg items
  parts = .array~new
  do it over items
    parts~append(it~ebnf)
  end
  return parts~makeString("L", " ")
