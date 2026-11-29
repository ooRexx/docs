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
-- ebnf2svg.rex -- Generate SVG railroad diagrams from an EBNF grammar
--
-- Reads a grammar written in the W3C EBNF notation used by the ooRexx
-- documentation (the *.ebnf files under ${book}/en-US/images) and writes
-- one SVG file per production, named after the production, next to the
-- grammar.  Pure ooRexx: no Java, no external tools.
--
-- The diagrams follow the look of Gunther Rademacher's Railroad Diagram
-- Generator (rr), which produced the ooRexx diagrams until 2026, and the
-- conventions of the IBM syntax diagrams:
--
--   - The main path runs from the double arrow on the left to the double
--     arrow on the right.
--   - Required items are on the main path; optional items are below it.
--   - A repeatable item has a return path above it; a separator to be
--     written between the repetitions is drawn on the return path.
--   - A DEFAULT is drawn ABOVE the main path: it is what you get when
--     you omit the item (IBM syntax diagrams, DITA importance="default").
--
-- The grammar notation
-- --------------------
--
--   name ::= expression      a production; one diagram per production.
--                            Several productions with the same name are
--                            drawn as one diagram with the alternatives.
--   'text'  "text"           a terminal (drawn in a rounded box).
--   name                     a nonterminal (drawn in a square box).
--   A B                      sequence.
--   A | B                    choice.  An empty alternative, as in
--                            ( A | ), makes the choice optional.
--   A?  A*  A+               optional, zero or more, one or more.
--   ( ... )                  grouping.
--   A - B                    drawn as a single hexagon labelled "A - B"
--                            (used for references to diagram fragments,
--                            as in ( WITH - fragment )).
--   /* ... */                comment.
--
-- And one extension to the W3C notation, for defaults:
--
--   $A                       in a choice, marks the alternative A as the
--                            default.  A choice with a default is
--                            optional: the main path is empty, the
--                            default is drawn above it and the other
--                            alternatives below it.  For example,
--
--                              ( $'PUBLIC' | 'PRIVATE' )
--                              ( ',' ( $'"N"' | option ) )?
--
--                            When an optional group ends with a choice
--                            with a default, what precedes the choice
--                            goes above the main path with the default:
--                            the second example is drawn like
--                            ( $( ',' '"N"' ) | ',' option ).
--
--                            The '$' prefix comes from Franz Hohenegger's
--                            BNF4OOo (WU Vienna, 2011), where it marks
--                            the default of an XML-EBNF choice.
--
-- Text before the first production is ignored (some grammars start with
-- a note on where they came from).
--
-- Like rr, the generator factors a few common patterns before drawing:
--
--   X (S X)*   and   (X S)* X    one or more X, separated by S (S is
--                                drawn on the return path)
--   X X*       and   X* X        one or more X
--   X*                           X on the return path, the main path
--                                empty
--   (X (S X)*)?                  the loop on the main path, with a
--                                bypass below it
--
-- Usage:
--   [rexx] ebnf2svg [options] grammar [production...]
--
-- Options:
--   --width n    wrap the main sequence of a diagram into several rows
--                when it is wider than n pixels (default 805, which
--                reproduces the wrapping of the diagrams that rr made
--                for the ooRexx documentation)
--   --out dir    write the SVG files to dir (default: the directory of
--                the grammar)
--   --help, -h   show the help
--
-- The ".ebnf" extension of the grammar may be omitted.  When production
-- names are given, only those diagrams are generated.
--
-- Changes:
--   - 20260317: first version (runs rr.war and extract_svg_from_rr_xhtml.rex)
--   - 20261115: CATCH instead of SIGNAL ON SYNTAX (RFE #31; needs ooRexx
--     r13514 or later)
--   - 20261126: moved to docs/trunk/tools/RailRoadDiagrams; also look for
--     rr.war in the rr-* subdirectories
--   - 20261126: self-contained: parses the grammar and draws the SVGs
--     itself, without Java and rr.war; defaults ($), drawn above the main
--     path, as in the IBM syntax diagrams (Rony G. Flatscher's request)
--
--------------------------------------------------------------------------------

/*-- Run Main, and handle its errors ---------------------------------------*/

  Parse Source . . myPath
  myName = FileSpec("name", myPath)
  If myName~caselessEndsWith(".rex") Then
    myName = Left(myName, Length(myName) - 4)

  Do
    exitCode = Main(myName, Arg(1))
  Catch co = Syntax
    If co~code == 98.900 | co~code == 93.900 Then
     .error~say(myName":" co~message)
    Else Do
     .error~say(myName": SYNTAX error" co~code "at line" co~position":" -
        co~errorText)
     .error~say(myName":" co~message)
    End
    Exit 1
  End

  Exit exitCode

/*-- Main program ----------------------------------------------------------*/

::Routine Main
  Use Strict Arg myName, args = ""

  maxWidth = 805
  outDir   = ""
  ebnfFile = ""
  only     = .Set~new

  Do While args \= ""
    Parse Var args word args
    Select Case word
      When "--width" Then Do
        Parse Var args maxWidth args
        If \DataType(maxWidth, "W") Then Do
         .error~say(myName": --width requires a number.")
          Return 2
        End
      End
      When "--out" Then Do
        Parse Var args outDir args
        If outDir = "" Then Do
         .error~say(myName": --out requires a directory.")
          Return 2
        End
      End
      When "--rr" Then Do
        Parse Var args . args
       .error~say(myName": --rr ignored: rr.war is no longer used.")
      End
      When "--help", "-h" Then Do
        Say .resources~help~makeString~changeStr("myName", myName)
        Return 0
      End
      Otherwise Do
        If ebnfFile == "" Then ebnfFile = word
        Else only~put(word)
      End
    End
  End

  If ebnfFile == "" Then Do
    Say .resources~help~makeString~changeStr("myName", myName)
    Return 0
  End

  If \SysFileExists(ebnfFile), SysFileExists(ebnfFile".ebnf") Then
    ebnfFile = ebnfFile".ebnf"
  If \SysFileExists(ebnfFile) Then Do
   .error~say(myName": EBNF file '"ebnfFile"' not found.")
    Return 3
  End

  qualifiedEbnf = Qualify(ebnfFile)
  If outDir == "" Then outDir = FileSpec("location", qualifiedEbnf)
  Else Do
    If \SysIsFileDirectory(outDir) Then Do
     .error~say(myName": output directory '"outDir"' not found.")
      Return 3
    End
    outDir = Qualify(outDir)
    If \outDir~endsWith(.File~separator) Then
      outDir ||= .File~separator
  End

  Say myName": Processing '"qualifiedEbnf"'..."

  s = .Stream~new(qualifiedEbnf)
  s~open("read")
  source = s~charIn(1, s~chars)
  s~close

  grammar = .EBNF.Grammar~new(source, qualifiedEbnf)

  count = 0
  Do name Over grammar~names
    If only~items > 0, \only~hasIndex(name) Then Iterate
    diagram = .RR.Diagram~new(grammar~production(name), maxWidth)
    file = outDir || name".svg"
    .Stream~new(file)~~open("write replace")~~arrayOut(diagram~svg)~~close
    count += 1
  End

  Do name Over only
    If \grammar~names~hasItem(name) Then
     .error~say(myName": no production named '"name"'.")
  End

  Say myName": Done." count "SVG file(s) written to '"outDir"'."
  Return 0

/******************************************************************************/
/* The grammar                                                                */
/******************************************************************************/

--------------------------------------------------------------------------------
-- An EBNF grammar, parsed. NAMES is the list of production names, in the
-- order of their first appearance; PRODUCTION(name) is the tree of the
-- production, as nested arrays (see EBNF.Parser).
--------------------------------------------------------------------------------

::Class EBNF.Grammar Public

::Attribute names    Get

::Method init
  Expose names productions
  Use Strict Arg source, fileName

  names       = .Array~new
  productions = .Directory~new

  tokens = .EBNF.Tokenizer~new(source, fileName)~tokens

  -- A production starts with a name followed by "::="; the tokens before
  -- the first one are ignored
  starts = .Array~new
  Do i = 1 To tokens~items - 1
    If tokens[i]~type == "NAME", tokens[i+1]~value == "::=", -
       tokens[i+1]~type == "OP" Then starts~append(i)
  End

  Do k = 1 To starts~items
    first = starts[k]
    If k < starts~items Then last = starts[k+1] - 1
    Else last = tokens~items
    name = tokens[first]~value
    body = tokens~section(first + 2, last - first - 1)
    tree = .EBNF.Parser~new(body, name, fileName)~tree
    If \productions~hasIndex(name) Then Do
      names~append(name)
      productions[name] = .Array~of(tree)
    End
    Else productions[name]~append(tree)
  End

  If names~items == 0 Then
    Raise Syntax 98.900 Array(fileName": no productions found")

::Method production
  Expose productions
  Use Strict Arg name
  trees = productions[name]
  -- Several productions with the same name are alternatives
  If trees~items == 1 Then Return trees[1]
  Return .Array~of("C", trees, 0)

--------------------------------------------------------------------------------
-- The tokens of a grammar
--------------------------------------------------------------------------------

::Class EBNF.Token Public
::Attribute type
::Attribute value
::Attribute line
::Method init
  Expose type value line
  Use Strict Arg type, value, line

::Class EBNF.Tokenizer Public

::Attribute tokens Get

::Method init
  Expose tokens
  Use Strict Arg source, fileName

  tokens = .Array~new
  nameStart = XRange("A", "Z") || XRange("a", "z") || "_"
  nameChars = nameStart || XRange("0", "9") || ".-"
  white     = " " || "09"x || "0D"x || "0C"x
  ops       = "|?*+()-$"

  line = 1
  p    = 1
  len  = Length(source)

  Do While p <= len
    c = source[p]
    Select
      When c == "0A"x Then Do
        line += 1
        p += 1
      End
      When Pos(c, white) > 0 Then p += 1
      When source~match(p, "/*") Then Do
        q = Pos("*/", source, p + 2)
        If q == 0 Then
          Raise Syntax 98.900 Array(fileName":"line": unterminated comment")
        line += source~substr(p, q - p)~countStr("0A"x)
        p = q + 2
      End
      When c == "'" | c == '"' Then Do
        q = Pos(c, source, p + 1)
        If q == 0 Then
          Raise Syntax 98.900 Array(fileName":"line": unterminated literal")
        text = source~substr(p + 1, q - p - 1)
        If text~pos("0A"x) > 0 Then
          Raise Syntax 98.900 Array(fileName":"line": unterminated literal")
        tokens~append(.EBNF.Token~new("LIT", text, line))
        p = q + 1
      End
      When source~match(p, "::=") Then Do
        tokens~append(.EBNF.Token~new("OP", "::=", line))
        p += 3
      End
      When Pos(c, nameStart) > 0 Then Do
        q = Verify(source, nameChars, "N", p)
        If q == 0 Then q = len + 1
        tokens~append(.EBNF.Token~new("NAME", source~substr(p, q - p), line))
        p = q
      End
      When Pos(c, ops) > 0 Then Do
        tokens~append(.EBNF.Token~new("OP", c, line))
        p += 1
      End
      Otherwise Do
        tokens~append(.EBNF.Token~new("JUNK", c, line))
        p += 1
      End
    End
  End

--------------------------------------------------------------------------------
-- The parser of one production. The tree is made of arrays:
--
--   ("T", text)             terminal
--   ("N", name)             nonterminal
--   ("X", text)             "A - B", drawn as a hexagon
--   ("E")                   empty
--   ("S", items)            sequence (items is an array of trees)
--   ("C", alts, default)    choice; default is the index of the default
--                           alternative, or 0
--   ("O", tree)             optional
--   ("Z", tree)             zero or more
--   ("P", tree)             one or more
--------------------------------------------------------------------------------

::Class EBNF.Parser Public

::Attribute tree Get

::Method init
  Expose tokens pos name fileName tree
  Use Strict Arg tokens, name, fileName
  pos = 1
  tree = self~expression
  If pos <= tokens~items Then self~error("unexpected" self~describe)

::Method peek
  Expose tokens pos
  If pos > tokens~items Then Return ""
  token = tokens[pos]
  If token~type == "OP" Then Return token~value
  Return "<"token~type">"

::Method next
  Expose tokens pos
  pos += 1
  Return tokens[pos - 1]

::Method describe
  Expose tokens pos
  If pos > tokens~items Then Return "end of production"
  token = tokens[pos]
  Select Case token~type
    When "LIT"  Then Return "literal '"token~value"'"
    When "NAME" Then Return "name '"token~value"'"
    Otherwise        Return "'"token~value"'"
  End

::Method error
  Expose tokens pos name fileName
  Use Strict Arg message
  If pos <= tokens~items Then line = tokens[pos]~line
  Else line = tokens[tokens~items]~line
  Raise Syntax 98.900 Array(fileName":"line": production '"name"':" message)

-- expression := ['$'] sequence ( '|' ['$'] sequence )*
::Method expression
  alts = .Array~new
  default = 0
  Loop
    If self~peek == "$" Then Do
      self~next
      If default > 0 Then
        self~error("more than one default ($) in a choice")
      default = alts~items + 1
    End
    alts~append(self~sequence)
    If self~peek \== "|" Then Leave
    self~next
  End
  If alts~items == 1 Then Do
    If default > 0 Then
      self~error("a default ($) needs a choice with other alternatives")
    Return alts[1]
  End
  If default > 0, alts[default][1] == "E" Then
    self~error("the default ($) cannot be the empty alternative")
  Return .Array~of("C", alts, default)

-- sequence := item*
::Method sequence
  items = .Array~new
  Loop
    next = self~peek
    If next == "" | next == "|" | next == ")" Then Leave
    items~append(self~item)
  End
  If items~items == 0 Then Return .Array~of("E")
  If items~items == 1 Then Return items[1]
  Return .Array~of("S", items)

-- item := primary ( '?' | '*' | '+' )* ( '-' primary )?
::Method item
  tree = self~primary
  Loop
    Select Case self~peek
      When "?" Then tree = .Array~of("O", tree)
      When "*" Then tree = .Array~of("Z", tree)
      When "+" Then tree = .Array~of("P", tree)
      Otherwise Leave
    End
    self~next
  End
  If self~peek == "-" Then Do
    self~next
    right = self~primary
    If WordPos(tree[1], "T N") == 0 | WordPos(right[1], "T N") == 0 Then
      self~error("'-' is only supported between two names or literals")
    tree = .Array~of("X", tree[2] "-" right[2])
  End
  Return tree

-- primary := name | literal | '(' expression ')'
::Method primary
  Select Case self~peek
    When "<NAME>" Then Return .Array~of("N", self~next~value)
    When "<LIT>"  Then Return .Array~of("T", self~next~value)
    When "("      Then Do
      self~next
      tree = self~expression
      If self~peek \== ")" Then self~error("')' expected, found" self~describe)
      self~next
      Return tree
    End
    When "<JUNK>" Then self~error("unexpected character" self~describe)
    When ""       Then self~error("unexpected end of production")
    Otherwise          self~error("unexpected" self~describe)
  End

/******************************************************************************/
/* From the tree to the diagram                                               */
/******************************************************************************/

--------------------------------------------------------------------------------
-- RR.Build turns a tree into a diagram node, factoring the loops on the way
--------------------------------------------------------------------------------

::Routine RR.Build Public
  Use Strict Arg tree

  Select Case tree[1]
    When "T" Then Return .RR.Box~new("terminal",    tree[2])
    When "N" Then Return .RR.Box~new("nonterminal", tree[2])
    When "X" Then Return .RR.Box~new("special",     tree[2])
    When "E" Then Return .RR.Empty~new
    When "S" Then Return RR.BuildSequence(tree)
    When "L" Then Return .RR.Loop~new(RR.Build(tree[2]), RR.Build(tree[3]))
    When "Z" Then Do
      -- A single box goes on the return path; anything bigger goes on the
      -- main path, with a bypass below it (as rr does)
      node = RR.Build(tree[2])
      If node~isA(.RR.Box) Then Return .RR.Loop~new(.RR.Empty~new, node)
      Return .RR.Choice~new(.Array~new, .RR.Loop~new(node, .RR.Empty~new), -
        .Array~of(.RR.Empty~new))
    End
    When "P" Then Return .RR.Loop~new(RR.Build(tree[2]), .RR.Empty~new)
    When "O" Then Do
      hoisted = RR.HoistDefault(tree[2])
      If hoisted \== .nil Then Return RR.Build(hoisted)
      Return RR.Optional(RR.Build(tree[2]))
    End
    When "C" Then Return RR.BuildChoice(tree)
  End

--------------------------------------------------------------------------------
-- An optional sequence that ends with a choice with a default,
--
--   ( A B ( $D | X | Y ) )?   ->   ( $( A B D ) | A B X | A B Y )
--
-- so that what precedes the choice (usually a comma) goes above the main
-- path together with the default, as in the IBM diagrams. Returns .nil
-- when the tree is not like that.
--------------------------------------------------------------------------------

::Routine RR.HoistDefault
  Use Strict Arg tree
  items = RR.SeqItems(tree)
  If items~items < 2 Then Return .nil
  choice = items~lastItem
  If choice[1] \== "C" | choice[3] == 0 Then Return .nil
  prefix = items~section(1, items~items - 1)
  alts = .Array~new
  Do alt Over choice[2]
    alts~append(RR.Seq(prefix~copy~~appendAll(RR.SeqItems(alt))))
  End
  Return .Array~of("C", alts, choice[3])

--------------------------------------------------------------------------------
-- An optional node
--------------------------------------------------------------------------------

::Routine RR.Optional
  Use Strict Arg node

  If node~isEmpty Then Return node

  If node~isA(.RR.Choice) Then Do
    If node~above~items > 0 Then Return node      -- Has a default: optional
    If node~main~isEmpty Then Return node         -- Already optional
    below = .Array~of(node~main)~~appendAll(node~below)
    Return .RR.Choice~new(.Array~new, .RR.Empty~new, below)
  End

  -- A loop that goes through something keeps it on the main path, and
  -- gets a bypass below (rr does the same)
  If node~isA(.RR.Loop), \node~forward~isEmpty Then
    Return .RR.Choice~new(.Array~new, node, .Array~of(.RR.Empty~new))

  Return .RR.Choice~new(.Array~new, .RR.Empty~new, .Array~of(node))

--------------------------------------------------------------------------------
-- A choice
--------------------------------------------------------------------------------

::Routine RR.BuildChoice
  Use Strict Arg tree

  alts    = tree[2]
  default = tree[3]
  If default == 0 Then alts = RR.Factor(alts)

  defaultNode = .nil
  others      = .Array~new
  optional    = default > 0

  Do i = 1 To alts~items
    node = RR.Build(alts[i])
    If i == default Then Do
      defaultNode = node
      Iterate
    End
    If node~isEmpty Then Do
      optional = .True
      Iterate
    End
    -- A choice without a default inside a choice is flattened
    If node~isA(.RR.Choice), node~above~items == 0 Then Do
      If node~main~isEmpty Then optional = .True
      Else others~append(node~main)
      others~appendAll(node~below)
      Iterate
    End
    others~append(node)
  End

  If defaultNode \== .nil Then
    Return .RR.Choice~new(.Array~of(defaultNode), .RR.Empty~new, others)
  If optional Then
    Return .RR.Choice~new(.Array~new, .RR.Empty~new, others)
  -- An alternative that can be empty goes on the main path
  main = 1
  Do i = 1 To others~items
    If others[i]~nullable Then Do
      main = i
      Leave
    End
  End
  main = others~delete(main)
  -- Factoring may leave a single alternative: then there is no choice
  If others~items == 0 Then Return main
  Return .RR.Choice~new(.Array~new, main, others)

--------------------------------------------------------------------------------
-- The alternatives of a choice (without a default), factored like rr does:
-- nested choices are flattened, and alternatives that start (or end) with
-- the same item share it:
--
--   ( A B | A C | D )  ->  ( A ( B | C ) | D )
--   ( B A | C A | D )  ->  ( ( B | C ) A | D )
--------------------------------------------------------------------------------

::Routine RR.Factor
  Use Strict Arg alts

  -- Flatten
  flat = .Array~new
  Do alt Over alts
    If alt[1] == "C", alt[3] == 0 Then flat~appendAll(RR.Factor(alt[2]))
    Else flat~append(alt)
  End

  Loop
    changed = .False
    Do which Over "first", "last"
      groups = .Array~new      -- Indexes of the alternatives, by key
      keys   = .Directory~new
      Do i = 1 To flat~items
        items = RR.SeqItems(flat[i])
        If items~items == 0 Then Iterate
        If which == "first" Then key = RR.Signature(items[1])
        Else key = RR.Signature(items~lastItem)
        If \keys~hasIndex(key) Then Do
          keys[key] = .Array~new
          groups~append(keys[key])
        End
        keys[key]~append(i)
      End
      Do group Over groups
        If group~items < 2 Then Iterate
        rests = .Array~new
        Do i Over group
          items = RR.SeqItems(flat[i])
          If which == "first" Then Do
            shared = items[1]
            rests~append(RR.Seq(items~section(2)))
          End
          Else Do
            shared = items~lastItem
            rests~append(RR.Seq(items~section(1, items~items - 1)))
          End
        End
        choice = .Array~of("C", rests, 0)
        If which == "first" Then factored = RR.Seq(.Array~of(shared, choice))
        Else                     factored = RR.Seq(.Array~of(choice, shared))
        new = .Array~new
        Do i = 1 To flat~items
          If i == group[1] Then new~append(factored)
          Else If group~hasItem(i) Then Nop
          Else new~append(flat[i])
        End
        flat = new
        changed = .True
        Leave
      End
      If changed Then Leave
    End
    If \changed Then Leave
  End

  Return flat

--------------------------------------------------------------------------------
-- A sequence. Loops are factored here:
--
--   X (S X)*  ->  ("L", X, S)        (X S)* X  ->  ("L", X, S)
--
-- where X and S are sequences, and S may be empty (X X*, X* X).
--------------------------------------------------------------------------------

::Routine RR.BuildSequence
  Use Strict Arg tree

  items = RR.SeqItems(tree)
  out   = .Array~new

  i = 1
  Do Label next While i <= items~items
    item = items[i]
    If item[1] == "Z" Then Do
      body = RR.SeqItems(item[2])
      n = body~items

      -- X (S X)*: the end of the body is what comes before the star
      Do m = Min(n, out~items) To 1 By -1
        If RR.SameItems(out, out~items - m + 1, body, n - m + 1, m) Then Do
          forward = out~section(out~items - m + 1)
          Do m; out~delete(out~items); End
          out~append(.Array~of("L", RR.Seq(forward), -
            RR.Seq(body~section(1, n - m))))
          i += 1
          Iterate next
        End
      End

      -- (X S)* X: the start of the body is what comes after the star
      Do m = Min(n, items~items - i) To 1 By -1
        If RR.SameItems(items, i + 1, body, 1, m) Then Do
          out~append(.Array~of("L", RR.Seq(body~section(1, m)), -
            RR.Seq(body~section(m + 1))))
          i += m + 1
          Iterate next
        End
      End
    End
    out~append(item)
    i += 1
  End

  If out~items == 1 Then Return RR.Build(out[1])
  nodes = .Array~new
  Do item Over out
    node = RR.Build(item)
    If node~isA(.RR.Sequence) Then nodes~appendAll(node~items)
    Else If \node~isEmpty Then nodes~append(node)
  End
  If nodes~items == 0 Then Return .RR.Empty~new
  If nodes~items == 1 Then Return nodes[1]
  Return .RR.Sequence~new(nodes)

-- The items of a tree seen as a sequence (nested sequences flattened)
::Routine RR.SeqItems
  Use Strict Arg tree
  If tree[1] == "E" Then Return .Array~new
  If tree[1] \== "S" Then Return .Array~of(tree)
  items = .Array~new
  Do item Over tree[2]
    items~appendAll(RR.SeqItems(item))
  End
  Return items

-- A tree from an array of items
::Routine RR.Seq
  Use Strict Arg items
  If items~items == 0 Then Return .Array~of("E")
  If items~items == 1 Then Return items[1]
  Return .Array~of("S", items)

::Routine RR.SameItems
  Use Strict Arg a, aStart, b, bStart, count
  Do k = 0 To count - 1
    If RR.Signature(a[aStart + k]) \== RR.Signature(b[bStart + k]) Then
      Return .False
  End
  Return .True

-- A string that identifies a tree, to compare trees
::Routine RR.Signature
  Use Strict Arg tree
  Select Case tree[1]
    When "T", "N", "X" Then Return tree[1]Length(tree[2])":"tree[2]
    When "E"           Then Return "E"
    When "O", "Z", "P" Then Return tree[1]"("RR.Signature(tree[2])")"
    When "L"           Then
      Return "L("RR.Signature(tree[2])","RR.Signature(tree[3])")"
    When "S" Then Do
      sig = "S("
      Do item Over RR.SeqItems(tree)
        sig ||= RR.Signature(item)","
      End
      Return sig")"
    End
    When "C" Then Do
      sig = "C"tree[3]"("
      Do alt Over tree[2]
        sig ||= RR.Signature(alt)"|"
      End
      Return sig")"
    End
  End

/******************************************************************************/
/* The diagram nodes                                                          */
/******************************************************************************/

--------------------------------------------------------------------------------
-- Every node knows its width (W), and how far it extends above (UP) and
-- below (DOWN) the line it is drawn on. DRAW(svg, x, y) draws it with its
-- left end at (x, y). The geometry is the one of rr: boxes 32 pixels high,
-- 10 pixels of line on each side of a box, arcs of radius 10, and at
-- least 12 pixels between the boxes of two alternatives.
--------------------------------------------------------------------------------

::Class RR.Node Public
::Attribute w
::Attribute up
::Attribute down
::Method isEmpty
  Return .False

-- Can the node be passed through without going through any box?
::Method nullable
  Return .False

::Constant Gap    12      -- Vertical space between alternatives
::Constant MinDy  32      -- Minimum distance between two parallel lines

-- Distance between a line and the next one below it
::Method distance Class
  Use Strict Arg upper, lower
  Return Max(upper~down + self~Gap + lower~up, self~MinDy)

::Method distance
  Forward To (self~class)

--------------------------------------------------------------------------------

::Class RR.Empty Public Subclass RR.Node
::Method init
  self~w = 0; self~up = 0; self~down = 0
::Method isEmpty
  Return .True
::Method nullable
  Return .True
::Method draw
  Return

--------------------------------------------------------------------------------
-- A box: a terminal (rounded), a nonterminal (square, with a link), or a
-- special (a hexagon)
--------------------------------------------------------------------------------

::Class RR.Box Public Subclass RR.Node

::Attribute kind
::Attribute text
::Attribute boxWidth

::Method init
  Expose kind text boxWidth
  Use Strict Arg kind, text
  width = .RR.Font~width(kind, text)
  If kind == "special" Then boxWidth = width + 30
  Else                      boxWidth = width + 20
  self~w    = boxWidth + 20
  self~up   = 16
  self~down = 16

::Method draw
  Expose kind text boxWidth
  Use Strict Arg svg, x, y

  svg~line(x, y, x + 10)
  bx   = x + 10
  top  = y - 16
  esc  = RR.Escape(text)
  Select Case kind
    When "terminal" Then Do
      svg~shape('<rect x="'bx+2'" y="'top+2'" width="'boxWidth'"' -
        'height="32" rx="10"/>')
      svg~shape('<rect x="'bx'" y="'top'" width="'boxWidth'"' -
        'height="32" class="terminal" rx="10"/>')
      svg~shape('<text class="terminal" x="'bx+10'" y="'y+4'">'esc'</text>')
    End
    When "nonterminal" Then Do
      svg~shape('<a xmlns:xlink="http://www.w3.org/1999/xlink"' -
        'xlink:href="#'esc'" xlink:title="'esc'">')
      svg~shape('   <rect x="'bx+2'" y="'top+2'" width="'boxWidth'"' -
        'height="32"/>')
      svg~shape('   <rect x="'bx'" y="'top'" width="'boxWidth'"' -
        'height="32" class="nonterminal"/>')
      svg~shape('   <text class="nonterminal" x="'bx+10'" y="'y+4'">' || -
        esc'</text></a>')
    End
    When "special" Then Do
      Do shadow = 2 To 0 By -2
        x0 = bx + shadow
        x1 = bx + boxWidth + shadow
        cy = y + shadow
        points = x0 cy x0+7 cy-16 x1-7 cy-16 x1 cy x1-7 cy+16 x0+7 cy+16
        If shadow == 0 Then class = ' class="regexp"'
        Else class = ""
        svg~shape('<polygon points="'points'"'class'/>')
      End
      svg~shape('<text class="regexp" x="'bx+15'" y="'y+4'">'esc'</text>')
    End
  End
  svg~line(bx + boxWidth, y, x + self~w)

--------------------------------------------------------------------------------

::Class RR.Sequence Public Subclass RR.Node

::Attribute items

::Method init
  Expose items
  Use Strict Arg items
  self~measure

::Method measure
  Expose items
  w = 0; up = 0; down = 0
  Do item Over items
    w   += item~w
    up   = Max(up, item~up)
    down = Max(down, item~down)
  End
  self~w = w; self~up = up; self~down = down

::Method nullable
  Expose items
  Do item Over items
    If \item~nullable Then Return .False
  End
  Return .True

::Method draw
  Expose items
  Use Strict Arg svg, x, y
  Do item Over items
    item~draw(svg, x, y)
    x += item~w
  End

--------------------------------------------------------------------------------
-- A choice: the alternatives ABOVE the main path (the default, if any),
-- the alternative on the MAIN path (maybe empty), and the alternatives
-- BELOW it. Each alternative is placed at an offset from the main path.
--------------------------------------------------------------------------------

::Class RR.Choice Public Subclass RR.Node

::Attribute above
::Attribute main
::Attribute below

::Method init
  Expose above main below aboveDy belowDy inner
  Use Strict Arg above, main, below

  inner = main~w
  Do alt Over above; inner = Max(inner, alt~w); End
  Do alt Over below; inner = Max(inner, alt~w); End
  self~w = inner + 40

  -- Offsets of the alternatives below the main path...
  belowDy = .Array~new
  previous = main; dy = 0
  Do alt Over below
    dy += self~distance(previous, alt)
    belowDy~append(dy)
    previous = alt
  End
  If below~items > 0 Then self~down = dy + below~lastItem~down
  Else self~down = main~down

  -- ...and above it (the first one is the nearest)
  aboveDy = .Array~new
  previous = main; dy = 0
  Do alt Over above
    dy += self~distance(alt, previous)
    aboveDy~append(dy)
    previous = alt
  End
  If above~items > 0 Then self~up = dy + above~lastItem~up
  Else self~up = main~up

::Method nullable
  Expose above main below
  If above~items > 0 Then Return .True
  If main~nullable Then Return .True
  Do alt Over below
    If alt~nullable Then Return .True
  End
  Return .False

::Method draw
  Expose above main below aboveDy belowDy inner
  Use Strict Arg svg, x, y

  right = x + self~w

  svg~line(x, y, x + 20)
  main~draw(svg, x + 20, y)
  svg~line(x + 20 + main~w, y, right)

  Do i = 1 To below~items
    dy = belowDy[i]
    alt = below[i]
    svg~path("M"||x y "q10 0 10 10 v"dy-20 "q0 10 10 10")
    alt~draw(svg, x + 20, y + dy)
    svg~line(x + 20 + alt~w, y + dy, right - 20)
    svg~path("M"right-20 y+dy "q10 0 10 -10 v"20-dy "q0 -10 10 -10")
  End

  Do i = 1 To above~items
    dy = aboveDy[i]
    alt = above[i]
    svg~path("M"||x y "q10 0 10 -10 v"20-dy "q0 -10 10 -10")
    alt~draw(svg, x + 20, y - dy)
    svg~line(x + 20 + alt~w, y - dy, right - 20)
    svg~path("M"right-20 y-dy "q10 0 10 10 v"dy-20 "q0 10 10 10")
  End

--------------------------------------------------------------------------------
-- A loop: FORWARD on the main path, and BACK on the return path, above it.
-- One or more X is (X, empty); one or more X separated by S is (X, S);
-- zero or more X is (empty, X).
--------------------------------------------------------------------------------

::Class RR.Loop Public Subclass RR.Node

::Attribute forward
::Attribute back

::Method init
  Expose forward back dy
  Use Strict Arg forward, back
  self~w    = Max(forward~w, back~w) + 40
  dy        = self~distance(back, forward)
  self~up   = dy + back~up
  self~down = forward~down

::Method nullable
  Expose forward
  Return forward~nullable

::Method draw
  Expose forward back dy
  Use Strict Arg svg, x, y

  right = x + self~w

  svg~line(x, y, x + 20)
  forward~draw(svg, x + 20, y)
  svg~line(x + 20 + forward~w, y, right)

  -- Up on the right, back from right to left, and down on the left
  svg~path("M"right-20 y "q10 0 10 -10 v"20-dy "q0 -10 -10 -10")
  back~draw(svg, x + 20, y - dy)
  svg~line(x + 20 + back~w, y - dy, right - 20)
  svg~path("M"||(x+20) y-dy "q-10 0 -10 10 v"dy-20 "q0 10 10 10")

/******************************************************************************/
/* The diagram                                                                */
/******************************************************************************/

--------------------------------------------------------------------------------
-- A complete diagram: the start and end marks, and the rows (a main
-- sequence wider than maxWidth is wrapped into several rows, joined by
-- dotted lines, as rr does). SVG returns the lines of the SVG file.
--------------------------------------------------------------------------------

::Class RR.Diagram Public

::Attribute svg Get

::Method init
  Expose svg
  Use Strict Arg tree, maxWidth

  node = RR.Build(tree)
  rows = self~wrap(node, maxWidth)

  out = .RR.Svg~new
  x0  = 19                                -- Where the first node starts
  y   = 1
  width = 0
  Do r = 1 To rows~items
    row = rows[r]
    y += row~up
    If r == 1 Then Do
      out~shape('<polygon points="9' y '1' y-4 '1' y+4'"/>')
      out~shape('<polygon points="17' y '9' y-4 '9' y+4'"/>')
      out~line(17, y, x0)
    End
    Else out~path("M"||(x0-12) y "h2 m2 0 h2 m2 0 h2 m2 0 h2")
    row~draw(out, x0, y)
    e = x0 + row~w
    If r == rows~items Then Do
      out~line(e, y, e + 3)
      out~shape('<polygon points="'e+10 y e+18 y-4 e+18 y+4'"/>')
      out~shape('<polygon points="'e+10 y e+2 y-4 e+2 y+4'"/>')
      width = Max(width, e + 20)
    End
    Else Do
      out~path("M"e y "h2 m2 0 h2 m2 0 h2")
      width = Max(width, e + 12)
    End
    y += row~down
    If r < rows~items Then y += 2 + 30    -- Room for the shadows, and a gap
  End
  height = y + 4

  svg = out~lines(width, height)

-- Split the main sequence into rows no wider than maxWidth (a node wider
-- than that gets a row of its own)
::Method wrap
  Use Strict Arg node, maxWidth
  If \node~isA(.RR.Sequence) | node~w + 40 <= maxWidth Then
    Return .Array~of(node)
  rows = .Array~new
  current = .Array~new
  width = 0
  Do item Over node~items
    If current~items > 0, width + item~w + 40 > maxWidth Then Do
      rows~append(current)
      current = .Array~new
      width = 0
    End
    current~append(item)
    width += item~w
  End
  rows~append(current)
  Do r = 1 To rows~items
    If rows[r]~items == 1 Then rows[r] = rows[r][1]
    Else rows[r] = .RR.Sequence~new(rows[r])
  End
  Return rows

--------------------------------------------------------------------------------
-- The SVG being built: the shapes, in order, and the lines, collected in a
-- single path
--------------------------------------------------------------------------------

::Class RR.Svg Public

::Method init
  Expose shapes path
  shapes = .Array~new
  path   = .Array~new

::Method shape
  Expose shapes
  Use Strict Arg element
  shapes~append(element)

::Method path
  Expose path
  Use Strict Arg segment
  path~append(segment)

-- A horizontal line from (x1, y) to (x2, y)
::Method line
  Expose path
  Use Strict Arg x1, y, x2
  If x2 > x1 Then path~append("M"||x1 y "h"||(x2-x1))

::Method lines
  Expose shapes path
  Use Strict Arg width, height
  lines = .Array~new
  lines~append('<svg xmlns="http://www.w3.org/2000/svg"' -
    'width="'width'" height="'height'">')
  lines~appendAll(.resources~style)
  Do shape Over shapes
    lines~append("         "shape)
  End
  -- The path, in lines of reasonable length
  d = '         <path class="line" d="'
  first = .True
  Do segment Over path
    If Length(d) + Length(segment) > 100 Then Do
      lines~append(d)
      d = "            "
      first = .True
    End
    If first Then d ||= segment
    Else d ||= " "segment
    first = .False
  End
  lines~append(d'"/>')
  lines~append("</svg>")
  Return lines

--------------------------------------------------------------------------------
-- Text widths. The ooRexx diagrams use 12px Verdana (bold for terminals,
-- italic for nonterminals), with Verdana's look-alikes as fallbacks; the
-- widths below were measured on the diagrams that rr generated for the
-- documentation, so that the new diagrams keep their proportions.
--------------------------------------------------------------------------------

::Class RR.Font Public

::Method init Class
  Expose widths
  widths = .Directory~new
  Do line Over .resources~widths
    If line~strip == "" Then Iterate
    Parse Var line kind values
    If \widths~hasIndex(kind) Then widths[kind] = .Array~new
    Do value Over values~makeArray(" ")
      If value \== "" Then widths[kind]~append(value)
    End
  End

-- The width of a text, rounded to an even number of pixels
::Method width Class
  Expose widths
  Use Strict Arg kind, text
  table = widths[kind~left(1)]
  sum = 0
  Do i = 1 To Length(text)
    c = text~subChar(i)~c2d
    Select
      When c >= 32, c <= 126 Then sum += table[c - 31]
      When c >= 192          Then sum += 8   -- First byte of a UTF-8 char
      Otherwise Nop                          -- Continuation bytes
    End
  End
  Return 2 * Format(sum / 2, , 0)

--------------------------------------------------------------------------------

::Routine RR.Escape Public
  Use Strict Arg text
  Return text~changeStr("&", "&amp;")~changeStr("<", "&lt;") -
             ~changeStr(">", "&gt;")~changeStr('"', "&quot;")

/******************************************************************************/
/* Resources                                                                  */
/******************************************************************************/

::Resource help
myName - Generate SVG railroad diagrams from an EBNF grammar

Usage: [rexx] myName [options] grammar [production...]

  grammar        an EBNF file; the ".ebnf" extension may be omitted
  production     generate only the diagrams of these productions

Options:
  --width n      wrap a diagram into several rows when it is wider than
                 n pixels (default 805)
  --out dir      write the SVG files to dir (default: the directory of
                 the grammar)
  --help, -h     show this help

One SVG file is written per production, named after it.

The grammar uses the W3C EBNF notation (name ::= expression, 'terminal',
nonterminal, A B, A | B, A?, A*, A+, ( ), A - B, /* comment */), plus a
'$' before an alternative of a choice to mark it as the default:

  ( $'PUBLIC' | 'PRIVATE' )

A choice with a default is optional; the default is drawn above the main
path, as in the IBM syntax diagrams.
::END

-- The style of the ooRexx diagrams (from rexxextensions/en-US/images/
-- json_init.svg, 2023-02-04; the same as extract_svg_from_rr_xhtml.rex)
::Resource style
         <defs>
            <style type="text/css">
               @namespace "http://www.w3.org/2000/svg";
               .line                 {fill: none; stroke: #1F1F1F;}
               .bold-line            {stroke: #0A0A0A; shape-rendering: crispEdges; stroke-width:
               2; }
               .thin-line            {stroke: #0F0F0F; shape-rendering: crispEdges}
               .filled               {fill: #1F1F1F; stroke: none;}
               text.terminal         {font-family: Verdana, Sans-serif;
               font-size: 12px;
               fill: #0A0A0A;
               font-weight: bold;
               }
               text.nonterminal      {font-family: Verdana, Sans-serif; font-style: italic;
               font-size: 12px;
               fill: #0D0D0D;
               }
               text.regexp           {font-family: Verdana, Sans-serif;
               font-size: 12px;
               fill: #0F0F0F;
               }
               rect, circle, polygon {fill: #1F1F1F; stroke: #1F1F1F;}
               rect.terminal         {fill: #CCCCCC; stroke: #1F1F1F;}
               rect.nonterminal      {fill: #E3E3E3; stroke: #1F1F1F;}
               rect.text             {fill: none; stroke: none;}
               polygon.regexp        {fill: #EFEFEF; stroke: #1F1F1F;}

            </style>
         </defs>
::END

-- Widths, in pixels, of the characters 32 (blank) to 126 (~): t for the
-- terminals, n for the nonterminals, s for the specials
::Resource widths
t 4.22 5.49 6.85 10.08 8.37 12.06 10.50 3.68 6.86 6.46 6.29 10.08 4.57 5.63 4.00 8.28
t 8.37 8.37 8.43 8.37 8.37 8.37 8.37 8.37 8.37 8.37 4.93 4.81 10.08 10.54 10.08 6.98
t 12.04 9.24 8.98 9.16 9.96 8.13 7.88 9.77 9.71 6.30 4.48 8.51 7.90 11.51 9.97 10.82
t 8.99 10.75 9.27 8.98 8.19 9.66 9.05 14.12 9.10 8.60 8.28 5.50 4.40 5.50 10.08 9.43
t 6.02 8.06 8.48 6.81 8.23 8.04 5.06 8.25 8.46 4.12 4.80 7.55 4.03 12.59 8.39 8.10
t 8.13 8.13 6.04 7.07 5.25 8.54 7.89 12.00 8.10 8.07 6.88 8.57 4.40 8.57 10.00
n 4.05 5.10 5.86 10.67 8.10 12.10 9.93 3.50 4.97 4.97 6.37 10.67 4.05 4.59 4.05 4.29
n 8.10 8.30 8.28 8.10 8.10 8.10 8.10 8.10 8.10 8.10 4.29 4.29 10.67 10.67 10.67 6.76
n 12.73 8.71 8.73 8.89 9.80 8.04 7.32 9.87 9.57 3.75 3.75 8.35 7.09 10.99 9.52 10.02
n 7.68 10.02 8.85 8.08 7.78 9.32 8.71 12.59 8.72 7.78 8.72 4.97 4.29 4.97 10.67 8.27
n 6.37 7.90 8.05 6.15 7.97 7.92 4.07 7.90 7.91 3.25 3.72 6.77 3.12 11.51 7.89 7.93
n 7.89 7.97 5.10 7.00 4.90 8.00 7.01 10.21 6.95 6.88 6.47 8.10 4.29 8.10 10.67
s 3.96 5.00 5.73 10.45 7.93 11.85 9.72 3.43 4.86 4.86 6.23 10.45 3.96 4.50 3.96 4.20
s 7.93 7.93 7.93 7.93 7.93 7.93 7.93 7.93 7.93 7.93 4.20 4.20 10.45 10.45 10.45 6.62
s 12.47 8.53 8.55 8.71 9.60 7.88 7.17 9.66 9.38 3.68 3.68 8.18 6.95 10.76 9.33 9.81
s 7.52 9.81 8.66 7.91 7.62 9.13 8.53 12.33 8.54 7.62 8.54 4.86 4.20 4.86 10.45 6.23
s 6.23 7.64 7.91 6.85 7.91 7.67 4.39 7.91 7.90 3.46 3.46 7.22 3.46 12.15 7.90 7.63
s 7.91 7.91 5.13 6.50 4.89 7.90 7.38 10.20 7.38 7.38 6.54 7.93 4.20 7.93 10.45
::END
