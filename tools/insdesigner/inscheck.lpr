program inscheck;

{$MODE DELPHI}
{$H+}

{===========================================================================
    InsDesigner's file layer, without the GUI.

    A form cannot be unit tested, so the reading, the model, the writing and
    the seven in eight packing are exercised here instead - through the same
    two units the editor uses, from a command line, in a second.

        inscheck <file.mma> [out.syx]

    Three things are checked:

      1  records read from the .mma, pushed THROUGH the model and emitted
         again are the same records.  This is the one that matters: it is
         the only thing that catches a field the writer emits and the reader
         quietly ignores, which would otherwise show up as somebody's patch
         bank coming back subtly wrong months later.

      2  the .syx those records produce decodes back to them.

      3  an .mma rebuilt from them reads back to the same records.

    Compared as a SET keyed by type, index and page - not in order.  Order
    is not meaningful in either container and real files disagree about it:
    test/pulse1.mma writes every core and wave page first and all the pulse
    tables afterwards, while the editor writes each patch's pages together.
    Both are correct and the engine cannot tell.

    The cross-implementation check - that tools/mkbank.py decodes what this
    writes - lives in Python, where mkbank.py already is.  Write the .syx
    out with the second argument and check it there.
 ===========================================================================}

uses
    SysUtils, Classes, Generics.Collections,
    InsDesignerTypes, InsDesignerRecords;

var
    gFail: Integer = 0;


procedure Report(const AName, AProblem: string);
    begin
    if  AProblem = '' then
        WriteLn('  ok    ', AName)
    else
        begin
        WriteLn('  FAIL  ', AName, ' - ', AProblem);
        Inc(gFail);
        end;
    end;

{   Find one unclaimed record with this type, index and page.

    AUsed marks the ones already spoken for, which matters now that a
    sample larger than the sixteen bit size field arrives as SEVERAL page 1
    records under one key.  Returning the first match every time compared
    all ten of them against the same one and reported nine differences at
    byte 0 - a fault in the comparison, dressed up as a fault in the data. }
function Find(const AList: TInsRecordList; const ARec: TInsRecord;
        var AUsed: array of Boolean): Integer;
    var
    i: Integer;

    begin
    for i:= 0 to AList.Count - 1 do
        if  (not AUsed[i])
        and (AList[i].RType = ARec.RType)
        and (AList[i].Index = ARec.Index)
        and (AList[i].Page = ARec.Page) then
            begin
            AUsed[i]:= True;
            Exit(i);
            end;

    Result:= -1;
    end;

{   Empty when the two lists hold the same records, whatever order they are
    in, otherwise the first difference in words. }
function SameSet(const A, B: TInsRecordList): string;
    var
    i, j, k: Integer;
    used: array of Boolean;

    begin
{   A multiset, not a set.  Several records can share a key and each of
    them has to be matched exactly once. }
    SetLength(used, B.Count);

    for i:= 0 to B.Count - 1 do
        used[i]:= False;

{   NOT a count check.  B legitimately holds more than A - a bank that
    leaned on the engine to default its device map gains a 40/0/0 on the
    way out, which Added reports as a note because it is information
    gained rather than lost. }
    for i:= 0 to A.Count - 1 do
        begin
        j:= Find(B, A[i], used);

        if  j < 0 then
            Exit(Format('%.2x/%d/%d is missing',
                    [A[i].RType, A[i].Index, A[i].Page]));

        if  Length(A[i].Data) <> Length(B[j].Data) then
            Exit(Format('%.2x/%d/%d is %d bytes against %d',
                    [A[i].RType, A[i].Index, A[i].Page,
                     Length(A[i].Data), Length(B[j].Data)]));

        for k:= 0 to Length(A[i].Data) - 1 do
            if  A[i].Data[k] <> B[j].Data[k] then
                Exit(Format('%.2x/%d/%d differs at byte %d, $%.2x against '
                        + '$%.2x',
                        [A[i].RType, A[i].Index, A[i].Page, k,
                         A[i].Data[k], B[j].Data[k]]));
        end;

    Result:= '';
    end;

{   What B has and A did not.  Not a failure: writing a map a bank was
    leaning on the engine to default gains information rather than losing
    it.  Worth saying out loud all the same, because a record appearing
    unexpectedly is exactly how you would notice a bug in the emitter. }
function Added(const A, B: TInsRecordList): string;
    var
    i: Integer;
    used: array of Boolean;

    begin
    Result:= '';

{   Its own claim list, so that N records under one key report as added
    only when A has fewer than N of them - not the moment A has any. }
    SetLength(used, A.Count);

    for i:= 0 to A.Count - 1 do
        used[i]:= False;

    for i:= 0 to B.Count - 1 do
        if  Find(A, B[i], used) < 0 then
            Result:= Result + Format(' %.2x/%d/%d',
                    [B[i].RType, B[i].Index, B[i].Page]);
    end;

function Payload(const A: TInsRecordList): Integer;
    var
    i: Integer;

    begin
    Result:= 0;

    for i:= 0 to A.Count - 1 do
        Result:= Result + Length(A[i].Data);
    end;

{   The MIDI file the chunks were stapled to: everything up to the first
    chunk that is ours. }
function BareMID(const AData: TMemoryStream): TMemoryStream;
    var
    raw: TBytes;
    tag: AnsiString;
    p, ln: Int64;

    begin
    AData.Position:= 0;
    SetLength(raw, AData.Size);

    if  Length(raw) > 0 then
        AData.ReadBuffer(raw[0], Length(raw));

    p:= 0;

    while p + 8 <= Length(raw) do
        begin
        SetLength(tag, 4);
        Move(raw[p], tag[1], 4);

        if  (tag = LIT_TOK_M65D)
        or  (tag = LIT_TOK_M65B) then
            Break;

        ln:= (Int64(raw[p + 4]) shl 24) or (Int64(raw[p + 5]) shl 16)
                or (Int64(raw[p + 6]) shl 8) or Int64(raw[p + 7]);

        p:= p + 8 + ln;
        end;

    Result:= TMemoryStream.Create;

    if  p > 0 then
        Result.WriteBuffer(raw[0], p);
    end;


procedure CheckFile(const AMMA, ASYX: string);
    var
    src, syx, mma, bare: TMemoryStream;
    a, b, c, unk: TInsRecordList;
    map: TDeviceMap;
    voices, samples, fmvoc: TPatchBank;
    i: Integer;

    begin
    WriteLn(ExtractFileName(AMMA));

    src:= TMemoryStream.Create;
    src.LoadFromFile(AMMA);

    a:= ReadMMA(src);

    map:= TDeviceMap.Create;
    voices:= TPatchBank.Create;
    samples:= TPatchBank.Create;
    fmvoc:= TPatchBank.Create;
    unk:= TInsRecordList.Create(True);

    ApplyRecords(a, map, voices, samples, fmvoc, unk);

{   `carried through` is the number that matters on an FM bank now.  It
    counts records no class claimed, and a $30 among them means the
    reader let one past rather than that the file was odd. }
    WriteLn(Format('  %d records, %d bytes;  %d voices, %d samples, '
            + '%d FM, %d drum keys, %d carried through',
            [a.Count, Payload(a), voices.Count, samples.Count,
             fmvoc.Count, Length(map.Drums), unk.Count]));

{   1 - out of the model again }
    b:= TInsRecordList.Create(True);

    map.AddRecords(b);

    for i:= 0 to voices.Count - 1 do
        voices[i].AddRecords(b);

    for i:= 0 to samples.Count - 1 do
        samples[i].AddRecords(b);

    for i:= 0 to fmvoc.Count - 1 do
        fmvoc[i].AddRecords(b);

    while unk.Count > 0 do
        b.Add(unk.Extract(unk[0]));

    Report('round trip through the model, nothing lost', SameSet(a, b));

    if  Added(a, b) <> '' then
        WriteLn('  note  written out but not in the source:', Added(a, b));

{   2 - the .syx decodes back }
    syx:= TMemoryStream.Create;
    WriteSysEx(b, syx, False);

    c:= ReadSysEx(syx);
    Report(Format('.syx (%d bytes) decodes to the same records',
            [syx.Size]), SameSet(b, c));
    c.Free;

{   3 - and so does a rebuilt .mma }
    bare:= BareMID(src);
    mma:= TMemoryStream.Create;
    WriteMMA(b, bare, mma);

    c:= ReadMMA(mma);
    Report(Format('.mma (%d bytes) reads back to the same records',
            [mma.Size]), SameSet(b, c));
    c.Free;

    if  ASYX <> '' then
        begin
        syx.SaveToFile(ASYX);
        WriteLn('  wrote ', ASYX);
        end;

    mma.Free;
    bare.Free;
    syx.Free;
    b.Free;
    unk.Free;

    for i:= 0 to voices.Count - 1 do
        voices[i].Free;

    for i:= 0 to samples.Count - 1 do
        samples[i].Free;

    for i:= 0 to fmvoc.Count - 1 do
        fmvoc[i].Free;

    voices.Free;
    samples.Free;
    fmvoc.Free;
    map.Free;
    a.Free;
    src.Free;
    end;


begin
if  ParamCount < 1 then
    begin
    WriteLn('usage: inscheck <file.mma> [out.syx]');
    Halt(2);
    end;

try
    if  ParamCount >= 2 then
        CheckFile(ParamStr(1), ParamStr(2))
    else
        CheckFile(ParamStr(1), '');

    except
    on E: Exception do
        begin
        WriteLn('  FAIL  ', E.ClassName, ': ', E.Message);
        Inc(gFail);
        end;
    end;

if  gFail <> 0 then
    WriteLn(gFail, ' check(s) failed');

Halt(Ord(gFail <> 0));
end.
