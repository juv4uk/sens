#!/usr/bin/env python3
import argparse, struct, zlib
from pathlib import Path
BLACK=(23,23,23); RED=(215,25,32); WHITE=(255,255,255)
HEADER_TRITS=18; TRITS_PER_BYTE=6; MAX_BYTES=3**HEADER_TRITS-1
SORN_MAGIC=b"SORN"; SORN_VERSION=1; SORN_HEADER=struct.Struct(">4sBQ")
def base3(value,width):
    if value<0 or value>=3**width: raise ValueError("value out of range")
    out=[0]*width
    for i in range(width-1,-1,-1): out[i]=value%3; value//=3
    return out
def from_base3(trits):
    value=0
    for t in trits:
        if t not in (0,1,2): raise ValueError("trit must be 0, 1 or 2")
        value=value*3+t
    return value
def encode_trits(data):
    if len(data)>MAX_BYTES: raise ValueError("payload exceeds 18-trit length header")
    out=base3(len(data),HEADER_TRITS)
    for b in data: out.extend(base3(b,TRITS_PER_BYTE))
    return out
def decode_trits(trits):
    if len(trits)<HEADER_TRITS: raise ValueError("missing length header")
    length=from_base3(trits[:HEADER_TRITS]); expected=HEADER_TRITS+length*TRITS_PER_BYTE
    if len(trits)!=expected: raise ValueError("trit stream length does not match header")
    out=bytearray()
    for p in range(HEADER_TRITS,expected,TRITS_PER_BYTE):
        value=from_base3(trits[p:p+TRITS_PER_BYTE])
        if value>255: raise ValueError("invalid byte value in six trits")
        out.append(value)
    return bytes(out)
def pack_trits(trits):
    """Pack five base-3 trits into one byte (0..242), padding final group with 2."""
    packed=bytearray()
    for p in range(0,len(trits),5):
        group=list(trits[p:p+5])
        group.extend([2]*(5-len(group)))
        packed.append(from_base3(group))
    return bytes(packed)
def unpack_trits(packed,count):
    if len(packed)!=(count+4)//5: raise ValueError("SORN packed length mismatch")
    out=[]
    for value in packed:
        if value>242: raise ValueError("invalid packed SORN trit group")
        out.extend(base3(value,5))
    if any(t!=2 for t in out[count:]): raise ValueError("invalid SORN tail padding")
    return out[:count]
def encode_sorn(data):
    trits=encode_trits(data)
    return SORN_HEADER.pack(SORN_MAGIC,SORN_VERSION,len(trits))+pack_trits(trits)
def decode_sorn(data):
    if len(data)<SORN_HEADER.size: raise ValueError("truncated SORN header")
    magic,version,count=SORN_HEADER.unpack(data[:SORN_HEADER.size])
    if magic!=SORN_MAGIC or version!=SORN_VERSION: raise ValueError("unsupported SORN signature/version")
    if count<HEADER_TRITS or count>HEADER_TRITS+MAX_BYTES*TRITS_PER_BYTE: raise ValueError("invalid SORN trit count")
    trits=unpack_trits(data[SORN_HEADER.size:],count)
    return decode_trits(trits)
def geometry(count):
    if count<1: raise ValueError("need at least one trit")
    n=1
    while n*(n+1)//2<count: n+=1
    size=2*n; pts=[]
    for a in range(1,2*n,2):
        for b in range(1,a+1,2): pts.append(((size-1+a)//2,(size-1+b)//2))
    return size,pts
def orbit(x,y,size):
    dx,dy=2*x+1-size,2*y+1-size
    pairs={(sx*dx,sy*dy) for sx in (-1,1) for sy in (-1,1)}|{(sx*dy,sy*dx) for sx in (-1,1) for sy in (-1,1)}
    return {((size-1+a)//2,(size-1+b)//2) for a,b in pairs}
def chunk(k,b): return struct.pack(">I",len(b))+k+b+struct.pack(">I",zlib.crc32(k+b)&0xffffffff)
def render(data):
    trits=encode_trits(data); size,pts=geometry(len(trits)); pixels=bytearray(WHITE*(size*size)); palette=(BLACK,RED,WHITE)
    for i,(x,y) in enumerate(pts):
        color=palette[trits[i]] if i<len(trits) else WHITE
        for px,py in orbit(x,y,size):
            o=(py*size+px)*3; pixels[o:o+3]=bytes(color)
    raw=b"".join(b"\0"+pixels[y*size*3:(y+1)*size*3] for y in range(size))
    ih=struct.pack(">IIBBBBB",size,size,8,2,0,0,0)
    return b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",ih)+chunk(b"IDAT",zlib.compress(raw,9))+chunk(b"IEND",b"")
def read_png(data):
    if not data.startswith(b"\x89PNG\r\n\x1a\n"): raise ValueError("not PNG")
    pos=8; size=None; comp=bytearray()
    while pos<len(data):
        if pos+12>len(data): raise ValueError("truncated PNG chunk")
        n=struct.unpack(">I",data[pos:pos+4])[0]; k=data[pos+4:pos+8]; body=data[pos+8:pos+8+n]
        crc=struct.unpack(">I",data[pos+8+n:pos+12+n])[0]
        if len(body)!=n or zlib.crc32(k+body)&0xffffffff!=crc: raise ValueError("bad PNG CRC")
        pos+=n+12
        if k==b"IHDR":
            w,h,d,c,co,f,it=struct.unpack(">IIBBBBB",body)
            if w!=h or w%2 or d!=8 or c!=2 or (co,f,it)!=(0,0,0): raise ValueError("unsupported PNG format")
            size=w
        elif k==b"IDAT": comp.extend(body)
        elif k==b"IEND": break
        else: raise ValueError("forbidden PNG chunk: "+repr(k))
    if size is None: raise ValueError("missing IHDR")
    raw=zlib.decompress(comp); stride=size*3
    if len(raw)!=size*(stride+1): raise ValueError("bad raster length")
    rows=[]
    for y in range(size):
        row=raw[y*(stride+1):(y+1)*(stride+1)]
        if row[0]!=0: raise ValueError("unsupported PNG filter")
        rows.append(row[1:])
    return size,rows
def decode_png(data):
    size,rows=read_png(data); capacity=(size//2)*(size//2+1)//2; _,pts=geometry(capacity)
    palette={BLACK:0,RED:1,WHITE:2}; trits=[]
    for x,y in pts:
        color=tuple(rows[y][x*3:x*3+3])
        if color not in palette: raise ValueError("pixel outside trit palette")
        for px,py in orbit(x,y,size):
            if tuple(rows[py][px*3:px*3+3])!=color: raise ValueError("mirror mismatch")
        trits.append(palette[color])
    if len(trits)<HEADER_TRITS: raise ValueError("raster too small for length header")
    length=from_base3(trits[:HEADER_TRITS]); required=HEADER_TRITS+length*TRITS_PER_BYTE
    if required>len(trits): raise ValueError("header length exceeds raster capacity")
    if any(t!=2 for t in trits[required:]): raise ValueError("non-white structural padding")
    return decode_trits(trits[:required])
def main():
    p=argparse.ArgumentParser(description="SENS trits: black=0, red=1, white=2"); s=p.add_subparsers(dest="cmd",required=True)
    for name in ("encode","decode","encode-sorn","decode-sorn"):
        q=s.add_parser(name); q.add_argument("input",type=Path); q.add_argument("output",type=Path)
    a=p.parse_args(); data=a.input.read_bytes(); a.output.write_bytes(render(data) if a.cmd=="encode" else decode_png(data) if a.cmd=="decode" else encode_sorn(data) if a.cmd=="encode-sorn" else decode_sorn(data))
if __name__=="__main__": main()
