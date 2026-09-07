unit InsDesignerRecords;

{$MODE DELPHI}
{$H+}

{===========================================================================
    The two containers.

    An .mma is a MIDI file with an M65D chunk and an M65B chunk stapled to
    the end.  A .syx is a stream of system exclusive messages.  They carry
    the SAME record sequence - type, index, page, size, bytes - and differ
    only in the wrapper, so everything here reduces to records and the model
    above never learns which one it was reading.

    The system exclusive half must agree with tools/mkbank.py and src/scott.s
    BYTE FOR BYTE.  That is checkable rather than hoped for:

        mkbank.py sysex --mma demo1.mma --syx a.syx
        InsDesigner: open demo1.mma, save as b.syx
        fc /b a.syx b.syx

    Two independent implementations of one format, each one the other's test.
    Change anything below and run it.
 ===========================================================================}

interface

uses
    Classes, SysUtils, InsDesignerTypes;

const
{   The frame, matching src/scott.s.  $7D is the manufacturer ID reserved
    for non-commercial use, which needs no registration; $44 is 'D' for
    Delia and $01 is the protocol version. }
    SYX_MFR = $7D;
    SYX_DEV = $44;
    SYX_VER = $01;

    CMD_BEGIN = $10;
    CMD_OPEN  = $11;
    CMD_DATA  = $12;
    CMD_CLOSE = $13;
    CMD_END   = $14;
    CMD_EDIT  = $15;

{   Decoded bytes per REC DATA.

    A free choice, because the receiver addresses by byte OFFSET rather than
    by chunk number - but it has to match mkbank.py or the two tools stop
    producing identical files.  128 packs to 147 and makes a 156 byte
    message, comfortably inside the 256 byte output buffer several sending
    tools default to.  256 byte chunks made 302 byte messages and MIDI-OX
    simply refused them. }
    VAL_SYX_CHUNK = 128;

    LIT_TOK_M65B: AnsiString = 'M65B';
    LIT_TOK_M65D: AnsiString = 'M65D';

{   The record types.  $50, the OPL's chip-global settings, is still
    reserved - designed in doc/OPL.md and built nowhere - and a file
    carrying one travels through this tool untouched.

    $30 no longer does.  ApplyRecords switches on it below and hands it
    to a TFMVocPatch. }
    REC_VOICE  = $10;
    REC_SAMPLE = $20;
    REC_OPL    = $30;
    REC_MAP    = $40;
    REC_SET    = $50;
    REC_CHIP   = $50;


procedure WriteRecordFrames(const ARecs: TInsRecordList;
        const AStream: TStream; const AMap: Boolean);
function  ReadRecordFrames(const AData: TBytes;
        const AList: TInsRecordList): Integer;

function  ReadMMA(const AStream: TStream): TInsRecordList;
procedure WriteMMA(const ARecs: TInsRecordList; const ASource: TStream;
        const ADest: TStream);

procedure WriteSysEx(const ARecs: TInsRecordList; const AStream: TStream;
        const AEdit: Boolean);
function  ReadSysEx(const AStream: TStream): TInsRecordList;

procedure ApplyRecords(const ARecs: TInsRecordList;
        const ADeviceMap: TDeviceMap;
        const AVoices, ASamples, AFMVoc: TPatchBank;
        const AUnknown: TInsRecordList);
function  SameRecords(const A, B: TInsRecordList): string;


implementation

type
    TByteBuf = record
        Data: TBytes;
        Len: Integer;
    end;


procedure BufInit(var ABuf: TByteBuf);
    begin
    SetLength(ABuf.Data, 256);
    ABuf.Len:= 0;
    end;

procedure BufPut(var ABuf: TByteBuf; const AValue: Byte);
    begin
    if  ABuf.Len >= Length(ABuf.Data) then
        SetLength(ABuf.Data, Length(ABuf.Data) * 2);

    ABuf.Data[ABuf.Len]:= AValue;
    Inc(ABuf.Len);
    end;


{===========================================================================
    Record frames
 ===========================================================================}

{   Which chunk a record belongs in.  M65D carries the device records -
    the channel map, the drum map and the chip settings, everything that
    configures the machine rather than describing an instrument - and
    M65B carries the patches. }
function IsDeviceRecord(const AType: Byte): Boolean;
    begin
    Result:= (AType = REC_MAP) or (AType = REC_SET);
    end;

{   The five byte header and the payload.  AMap selects which half of the
    list goes out - see IsDeviceRecord.

    M65D MUST be written first.  loadPatches in src/rene.s reads records
    until the FILE runs out rather than until its own chunk does, so
    anything after M65B is swallowed as if it were patch data. }
procedure WriteRecordFrames(const ARecs: TInsRecordList;
        const AStream: TStream; const AMap: Boolean);
    var
    i: Integer;
    r: TInsRecord;

    begin
    for i:= 0 to ARecs.Count - 1 do
        begin
        r:= ARecs[i];

        if  IsDeviceRecord(r.RType) <> AMap then
            Continue;

        AStream.WriteByte(r.RType);
        AStream.WriteByte(r.Index);
        AStream.WriteByte(r.Page);
        AStream.WriteByte((Length(r.Data) and $FF00) shr 8);
        AStream.WriteByte(Length(r.Data) and $FF);

        if  Length(r.Data) > 0 then
            AStream.WriteBuffer(r.Data[0], Length(r.Data));
        end;
    end;

{   Walk a chunk body by LENGTH, never by type.  A record this tool has
    never heard of is appended with the rest rather than stopping the
    read - which is what carried OPL banks through here unharmed for as
    long as there was no OPL editor, and what will do the same for
    whatever is added after it. }
function ReadRecordFrames(const AData: TBytes;
        const AList: TInsRecordList): Integer;
    var
    i, sz: Integer;
    r: TInsRecord;

    begin
    Result:= 0;
    i:= 0;

    while i + 5 <= Length(AData) do
        begin
        sz:= (AData[i + 3] shl 8) or AData[i + 4];

        if  i + 5 + sz > Length(AData) then
            raise EInsFormat.CreateFmt(
                    'record %.2x/%d/%d claims %d bytes and only %d are left',
                    [AData[i], AData[i + 1], AData[i + 2], sz,
                     Length(AData) - i - 5]);

        r:= TInsRecord.Create(AData[i], AData[i + 1], AData[i + 2], sz);

        if  sz > 0 then
            Move(AData[i + 5], r.Data[0], sz);

        AList.Add(r);
        Inc(Result);

        i:= i + 5 + sz;
        end;

    if  i <> Length(AData) then
        raise EInsFormat.CreateFmt('%d trailing bytes after the last record',
                [Length(AData) - i]);
    end;


{===========================================================================
    The .mma
 ===========================================================================}

{   Every chunk in a RIFF-ish file is a four byte tag, a four byte big
    endian length, then the body - and MThd and MTrk have that shape too,
    so walking from the start never mistakes sample data for a tag.  A
    plain search for 'M65B' would, sooner or later. }
function ReadMMA(const AStream: TStream): TInsRecordList;
    var
    raw: TBytes;
    tag: AnsiString;
    p, ln: Int64;
    body: TBytes;
    got: Boolean;

    begin
    AStream.Position:= 0;
    SetLength(raw, AStream.Size);

    if  Length(raw) > 0 then
        AStream.ReadBuffer(raw[0], Length(raw));

    Result:= TInsRecordList.Create(True);
    try
        got:= False;
        p:= 0;

        while p + 8 <= Length(raw) do
            begin
            SetLength(tag, 4);
            Move(raw[p], tag[1], 4);

            ln:= (Int64(raw[p + 4]) shl 24) or (Int64(raw[p + 5]) shl 16)
                    or (Int64(raw[p + 6]) shl 8) or Int64(raw[p + 7]);

            if  p + 8 + ln > Length(raw) then
                raise EInsFormat.CreateFmt(
                        'chunk %s at %d claims %d bytes and only %d are left',
                        [string(tag), p, ln, Length(raw) - p - 8]);

{   M65D before M65B, which is also the order they must come back out in. }
            if  (tag = LIT_TOK_M65D)
            or  (tag = LIT_TOK_M65B) then
                begin
                SetLength(body, ln);

                if  ln > 0 then
                    Move(raw[p + 8], body[0], ln);

                ReadRecordFrames(body, Result);
                got:= True;
                end;

            p:= p + 8 + ln;
            end;

        if  not got then
            raise EInsFormat.Create(
                    'no M65D or M65B chunk - is this a plain .mid rather '
                    + 'than an .mma?');

        finally
        end;
    end;

{   Append both chunks to a copy of a MIDI file. }
procedure WriteMMA(const ARecs: TInsRecordList; const ASource: TStream;
        const ADest: TStream);
    var
    body: TMemoryStream;

    procedure PutChunk(const ATag: AnsiString; const AMap: Boolean);
        begin
        body.Clear;
        WriteRecordFrames(ARecs, body, AMap);
        body.Position:= 0;

        ADest.Write(ATag[1], 4);

        ADest.WriteByte((body.Size and $FF000000) shr 24);
        ADest.WriteByte((body.Size and $FF0000) shr 16);
        ADest.WriteByte((body.Size and $FF00) shr 8);
        ADest.WriteByte(body.Size and $FF);

        ADest.CopyFrom(body, body.Size);
        end;

    begin
    ASource.Position:= 0;
    ADest.CopyFrom(ASource, ASource.Size);

    body:= TMemoryStream.Create;
    try
        PutChunk(LIT_TOK_M65D, True);
        PutChunk(LIT_TOK_M65B, False);

        finally
        body.Free;
        end;
    end;


{===========================================================================
    The .syx
 ===========================================================================}

{   A sixteen bit value as three seven bit bytes, most significant first. }
procedure PutSeven(var ABuf: TByteBuf; const AValue: Integer);
    begin
    BufPut(ABuf, (AValue shr 14) and $7F);
    BufPut(ABuf, (AValue shr 7) and $7F);
    BufPut(ABuf, AValue and $7F);
    end;

function GetSeven(const AData: TBytes; const AOffset: Integer): Integer;
    begin
    Result:= (AData[AOffset] shl 14) or (AData[AOffset + 1] shl 7)
            or AData[AOffset + 2];
    end;

{   One complete message, checksum and all.

    The sum is NEGATED so that the span from the command byte to the
    checksum inclusive adds to zero mod 128.  The receiver can then add
    bytes as they pass and test for zero at the end, holding no extra state
    - which is what matters when they arrive one at a time across several
    packets and nothing says which one is the checksum. }
procedure PutMessage(const AStream: TStream; const ACmd: Byte;
        const ABuf: TByteBuf);
    var
    i, sum: Integer;

    begin
    AStream.WriteByte($F0);
    AStream.WriteByte(SYX_MFR);
    AStream.WriteByte(SYX_DEV);
    AStream.WriteByte(SYX_VER);

    AStream.WriteByte(ACmd);
    sum:= ACmd;

    for i:= 0 to ABuf.Len - 1 do
        begin
        if  (ABuf.Data[i] and $80) <> 0 then
            raise EInsFormat.CreateFmt(
                    'command %.2x has a payload byte with bit 7 set', [ACmd]);

        AStream.WriteByte(ABuf.Data[i]);
        sum:= sum + ABuf.Data[i];
        end;

    AStream.WriteByte((-sum) and $7F);
    AStream.WriteByte($F7);
    end;

procedure PutBare(const AStream: TStream; const ACmd: Byte);
    var
    b: TByteBuf;

    begin
    BufInit(b);
    PutMessage(AStream, ACmd, b);
    end;

{   Seven in eight packing, the MIDI Sample Dump Standard idiom.  Seven data
    bytes become eight MIDI bytes, the first carrying their seven top bits.
    A short final group carries only as many as it has. }
procedure PutPacked(var ABuf: TByteBuf; const AData: TBytes;
        const AOffset, ACount: Integer);
    var
    i, j, n, msb: Integer;

    begin
    i:= 0;

    while i < ACount do
        begin
        n:= ACount - i;

        if  n > 7 then
            n:= 7;

        msb:= 0;

        for j:= 0 to n - 1 do
            if  (AData[AOffset + i + j] and $80) <> 0 then
                msb:= msb or (1 shl j);

        BufPut(ABuf, msb);

        for j:= 0 to n - 1 do
            BufPut(ABuf, AData[AOffset + i + j] and $7F);

        i:= i + n;
        end;
    end;

procedure UnPacked(const AData: TBytes; const AOffset, ACount: Integer;
        var ABuf: TByteBuf);
    var
    i, j, msb: Integer;

    begin
    i:= AOffset;

    while i < AOffset + ACount do
        begin
        msb:= AData[i];
        Inc(i);

        for j:= 0 to 6 do
            begin
            if  i >= AOffset + ACount then
                Break;

            if  (msb and (1 shl j)) <> 0 then
                BufPut(ABuf, AData[i] or $80)
            else
                BufPut(ABuf, AData[i]);

            Inc(i);
            end;
        end;
    end;

{   The whole transaction: BEGIN, every record as OPEN / DATA / CLOSE, then
    END carrying the count.

    That count is what the file route has instead of acknowledgements.  A
    per record checksum catches a record that arrived corrupted; nothing but
    counting catches one that never arrived at all.

    EDIT BEGIN is the same transaction with the reset left out, for a file
    carrying one changed patch - tweaking a filter should not wipe the
    channel map and every other instrument. }
procedure WriteSysEx(const ARecs: TInsRecordList; const AStream: TStream;
        const AEdit: Boolean);
    var
    i, off, n, sum: Integer;
    r: TInsRecord;
    b: TByteBuf;

    begin
    if  AEdit then
        PutBare(AStream, CMD_EDIT)
    else
        PutBare(AStream, CMD_BEGIN);

    for i:= 0 to ARecs.Count - 1 do
        begin
        r:= ARecs[i];

        if  (r.RType > $7F)
        or  (r.Index > $7F)
        or  (r.Page > $7F) then
            raise EInsFormat.CreateFmt(
                    'record %.2x/%d/%d does not fit the seven bit fields',
                    [r.RType, r.Index, r.Page]);

        BufInit(b);
        BufPut(b, r.RType);
        BufPut(b, r.Index);
        BufPut(b, r.Page);
        PutSeven(b, Length(r.Data));
        PutMessage(AStream, CMD_OPEN, b);

        off:= 0;

        while off < Length(r.Data) do
            begin
            n:= Length(r.Data) - off;

            if  n > VAL_SYX_CHUNK then
                n:= VAL_SYX_CHUNK;

            BufInit(b);
            PutSeven(b, off);
            PutPacked(b, r.Data, off, n);
            PutMessage(AStream, CMD_DATA, b);

            off:= off + n;
            end;

        sum:= 0;

        for n:= 0 to Length(r.Data) - 1 do
            sum:= sum + r.Data[n];

        BufInit(b);
        PutSeven(b, sum and $FFFF);
        PutMessage(AStream, CMD_CLOSE, b);
        end;

    BufInit(b);
    BufPut(b, (ARecs.Count shr 7) and $7F);
    BufPut(b, ARecs.Count and $7F);
    PutMessage(AStream, CMD_END, b);
    end;

{   Read a stream back to records, the way Delia will.

    Deliberately NOT written by running the writer backwards: it verifies
    every checksum, the declared size, the byte count and the record count,
    so a mistake shared by both halves still shows up as a mismatch against
    the source. }
function ReadSysEx(const AStream: TStream): TInsRecordList;
    var
    raw: TBytes;
    p, q, i, sum, cmd, sz, off, cnt: Integer;
    body: TBytes;
    cur: TInsRecord;
    curSize: Integer;
    buf: TByteBuf;
    begun: Boolean;

    begin
    AStream.Position:= 0;
    SetLength(raw, AStream.Size);

    if  Length(raw) > 0 then
        AStream.ReadBuffer(raw[0], Length(raw));

    Result:= TInsRecordList.Create(True);
    cur:= nil;
    curSize:= 0;
    begun:= False;
    cnt:= -1;
    p:= 0;

    try
        while p < Length(raw) do
            begin
            if  raw[p] <> $F0 then
                raise EInsFormat.CreateFmt('expected $F0 at %d, found $%.2x',
                        [p, raw[p]]);

            q:= p + 1;

            while (q < Length(raw)) and (raw[q] <> $F7) do
                Inc(q);

            if  q >= Length(raw) then
                raise EInsFormat.CreateFmt(
                        'message at %d has no $F7', [p]);

{   $F0, three identity bytes, a command, a checksum and $F7 is the shortest
    a message can legally be. }
            if  q - p < 6 then
                raise EInsFormat.CreateFmt('message at %d is %d bytes',
                        [p, q - p + 1]);

            if  (raw[p + 1] <> SYX_MFR)
            or  (raw[p + 2] <> SYX_DEV) then
                raise EInsFormat.CreateFmt(
                        'message at %d is not ours - $%.2x $%.2x',
                        [p, raw[p + 1], raw[p + 2]]);

            if  raw[p + 3] <> SYX_VER then
                raise EInsFormat.CreateFmt(
                        'message at %d is protocol version %d, not %d',
                        [p, raw[p + 3], SYX_VER]);

            sum:= 0;

            for i:= p + 4 to q - 1 do
                sum:= sum + raw[i];

            if  (sum and $7F) <> 0 then
                raise EInsFormat.CreateFmt(
                        'message at %d fails its checksum', [p]);

            cmd:= raw[p + 4];

            SetLength(body, q - 1 - (p + 5));

            if  Length(body) > 0 then
                Move(raw[p + 5], body[0], Length(body));

            case cmd of
                CMD_BEGIN, CMD_EDIT:
                    begun:= True;

                CMD_OPEN:
                    begin
                    if  not begun then
                        raise EInsFormat.Create(
                                'REC OPEN with no transaction open');

                    if  Length(body) < 6 then
                        raise EInsFormat.Create('REC OPEN is short');

                    if  Assigned(cur) then
                        raise EInsFormat.Create(
                                'REC OPEN while a record is still open');

                    curSize:= GetSeven(body, 3);
                    cur:= TInsRecord.Create(body[0], body[1], body[2],
                            curSize);
                    end;

                CMD_DATA:
                    begin
                    if  not Assigned(cur) then
                        raise EInsFormat.Create('REC DATA with no record');

                    if  Length(body) < 3 then
                        raise EInsFormat.Create('REC DATA is short');

                    off:= GetSeven(body, 0);

                    BufInit(buf);
                    UnPacked(body, 3, Length(body) - 3, buf);

                    if  off + buf.Len > curSize then
                        raise EInsFormat.CreateFmt(
                                'REC DATA at %d runs %d bytes past the '
                                + 'declared %d',
                                [off, off + buf.Len - curSize, curSize]);

                    if  buf.Len > 0 then
                        Move(buf.Data[0], cur.Data[off], buf.Len);
                    end;

                CMD_CLOSE:
                    begin
                    if  not Assigned(cur) then
                        raise EInsFormat.Create('REC CLOSE with no record');

                    if  Length(body) < 3 then
                        raise EInsFormat.Create('REC CLOSE is short');

                    sum:= 0;

                    for i:= 0 to Length(cur.Data) - 1 do
                        sum:= sum + cur.Data[i];

                    if  (sum and $FFFF) <> GetSeven(body, 0) then
                        raise EInsFormat.CreateFmt(
                                'record %.2x/%d/%d fails its checksum',
                                [cur.RType, cur.Index, cur.Page]);

                    Result.Add(cur);
                    cur:= nil;
                    end;

                CMD_END:
                    begin
                    if  Length(body) < 2 then
                        raise EInsFormat.Create('DEVICE END is short');

                    cnt:= (body[0] shl 7) or body[1];
                    end;
                end;

            p:= q + 1;
            end;

        if  Assigned(cur) then
            begin
            cur.Free;
            cur:= nil;
            raise EInsFormat.Create('the last record was never closed');
            end;

        if  not begun then
            raise EInsFormat.Create(
                    'no DEVICE BEGIN - is this a .syx for something else?');

        if  cnt < 0 then
            raise EInsFormat.Create('no DEVICE END');

{   The count is the only thing that catches a record which never arrived,
    so a mismatch is fatal rather than a warning. }
        if  cnt <> Result.Count then
            raise EInsFormat.CreateFmt(
                    'DEVICE END says %d records and %d arrived',
                    [cnt, Result.Count]);

        except
        if  Assigned(cur) then
            cur.Free;

        Result.Free;
        raise;
        end;
    end;

{===========================================================================
    Records into the model
 ===========================================================================}

{   Grow a bank until AIndex exists.  Indices arrive in order and contiguous
    from every writer we know of, but a gap must not silently shift every
    patch after it down one - so the gap is filled with real, default
    patches and the indices stay meaning what they said. }
function EnsurePatch(const ABank: TPatchBank; const AIndex: Integer;
        const AType: Byte): TPatch;
    var
    p: TPatch;

    begin
    while ABank.Count <= AIndex do
        begin
{       The record TYPE rather than a flag, because there are three
        kinds now and a Boolean cannot say three things.  The only
        caller is switching on this same value already, so nothing is
        translated on the way in and nothing can be translated wrongly.

        The else raises rather than picking a default: handing back the
        wrong class here would fill a bank with patches that read the
        wrong bytes and still saved without complaint. }
        case AType of
            REC_VOICE:  p:= TVoicePatch.Create;
            REC_SAMPLE: p:= TSamplePatch.Create;
            REC_OPL:    p:= TFMVocPatch.Create;

            else
                raise EInsFormat.CreateFmt(
                        'no patch class for record type $%.2x',
                        [AType]);
            end;

        p.Index:= ABank.Count;
        p.Meta:= 'Patch ' + IntToStr(ABank.Count + 1);

        ABank.Add(p);
        end;

    Result:= ABank[AIndex];
    end;

procedure ApplyRecords(const ARecs: TInsRecordList;
        const ADeviceMap: TDeviceMap;
        const AVoices, ASamples, AFMVoc: TPatchBank;
        const AUnknown: TInsRecordList);
    var
    i: Integer;
    r, c: TInsRecord;
    t: TPatch;
    took: Boolean;

    begin
    for i:= 0 to ARecs.Count - 1 do
        begin
        r:= ARecs[i];
        took:= False;

        case r.RType of
            REC_MAP,
            REC_SET:
                took:= ADeviceMap.ReadRecord(r);

            REC_VOICE:
                begin
                t:= EnsurePatch(AVoices, r.Index, REC_VOICE);
                took:= t.ReadRecord(r);
                end;

            REC_SAMPLE:
                begin
                t:= EnsurePatch(ASamples, r.Index, REC_SAMPLE);
                took:= t.ReadRecord(r);
                end;

            REC_OPL:
                begin
                t:= EnsurePatch(AFMVoc, r.Index, REC_OPL);
                took:= t.ReadRecord(r);
                end;
            end;

{   Anything this build does not understand - a reserved type, or a page a
    later version added - is kept verbatim and written back out.  Dropping
    it would turn opening and saving a file into a way of losing data. }
        if  (not took)
        and Assigned(AUnknown) then
            begin
            c:= TInsRecord.Create(r.RType, r.Index, r.Page, Length(r.Data));

            if  Length(r.Data) > 0 then
                Move(r.Data[0], c.Data[0], Length(r.Data));

            AUnknown.Add(c);
            end;
        end;
    end;

{   Empty when the two lists are identical, otherwise the first difference
    in words.  Used by the harness rather than by the program. }
function SameRecords(const A, B: TInsRecordList): string;
    var
    i, j: Integer;

    begin
    if  A.Count <> B.Count then
        Exit(Format('%d records against %d', [A.Count, B.Count]));

    for i:= 0 to A.Count - 1 do
        begin
        if  (A[i].RType <> B[i].RType)
        or  (A[i].Index <> B[i].Index)
        or  (A[i].Page <> B[i].Page) then
            Exit(Format('record %d is %.2x/%d/%d against %.2x/%d/%d',
                    [i, A[i].RType, A[i].Index, A[i].Page,
                     B[i].RType, B[i].Index, B[i].Page]));

        if  Length(A[i].Data) <> Length(B[i].Data) then
            Exit(Format('record %d (%.2x/%d/%d) is %d bytes against %d',
                    [i, A[i].RType, A[i].Index, A[i].Page,
                     Length(A[i].Data), Length(B[i].Data)]));

        for j:= 0 to Length(A[i].Data) - 1 do
            if  A[i].Data[j] <> B[i].Data[j] then
                Exit(Format(
                        'record %d (%.2x/%d/%d) differs at byte %d, '
                        + '$%.2x against $%.2x',
                        [i, A[i].RType, A[i].Index, A[i].Page, j,
                         A[i].Data[j], B[i].Data[j]]));
        end;

    Result:= '';
    end;

end.
