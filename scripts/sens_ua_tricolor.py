#!/usr/bin/env python3
import argparse, struct, zlib
from pathlib import Path
BLACK=(23,23,23); RED=(215,25,32); WHITE=(255,255,255)
def bits_of(data): return [(b>>i)&1 for b in data for i in range(7,-1,-1)]
def geometry(count):
    if count<1: raise ValueError("empty program")
    n=1
    while n*(n+1)//2<count: n+=1
    size=2*n; pts=[]
    for a in range(1,2*n,2):
        for b in range(1,a+1,2): pts.append(((size-1+a)//2,(size-1+b)//2))
    return size,pts
def orbit(x,y,size):
    dx,dy=2*x+1-size,2*y+1-size
    vals={(sx*dx,sy*dy) for sx in (-1,1) for sy in (-1,1)}|{(sx*dy,sy*dx) for sx in (-1,1) for sy in (-1,1)}
    return {( (size-1+a)//2,(size-1+b)//2) for a,b in vals}
def chunk(k,b): return struct.pack(">I",len(b))+k+b+struct.pack(">I",zlib.crc32(k+b)&0xffffffff)
def render(data):
    bits=bits_of(data); size,pts=geometry(len(bits)); pix=bytearray(WHITE*(size*size))
    for i,(x,y) in enumerate(pts):
        c=(BLACK if bits[i]==0 else RED) if i<len(bits) else WHITE
        for px,py in orbit(x,y,size):
            o=(py*size+px)*3; pix[o:o+3]=bytes(c)
    raw=b"".join(b"\0"+pix[y*size*3:(y+1)*size*3] for y in range(size))
    ih=struct.pack(">IIBBBBB",size,size,8,2,0,0,0)
    return b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",ih)+chunk(b"IDAT",zlib.compress(raw,9))+chunk(b"IEND",b"")
def read_png(data):
    if not data.startswith(b"\x89PNG\r\n\x1a\n"): raise ValueError("not PNG")
    p=8; size=None; comp=bytearray()
    while p<len(data):
        n=struct.unpack(">I",data[p:p+4])[0]; k=data[p+4:p+8]; b=data[p+8:p+8+n]
        crc=struct.unpack(">I",data[p+8+n:p+12+n])[0]
        if len(b)!=n or zlib.crc32(k+b)&0xffffffff!=crc: raise ValueError("bad PNG chunk")
        p+=n+12
        if k==b"IHDR":
            w,h,d,c,co,f,inter=struct.unpack(">IIBBBBB",b)
            if w!=h or w%2 or d!=8 or c!=2 or (co,f,inter)!=(0,0,0): raise ValueError("unsupported PNG")
            size=w
        elif k==b"IDAT": comp.extend(b)
        elif k==b"IEND": break
        else: raise ValueError("unexpected PNG metadata/chunk")
    if size is None: raise ValueError("missing IHDR")
    raw=zlib.decompress(comp); stride=size*3
    if len(raw)!=size*(stride+1): raise ValueError("bad raster length")
    rows=[]
    for y in range(size):
        r=raw[y*(stride+1):(y+1)*(stride+1)]
        if r[0]!=0: raise ValueError("unsupported filter")
        rows.append(r[1:])
    return size,rows
def decode_png(data):
    size,rows=read_png(data); _,pts=geometry((size//2)*(size//2+1)//2); out=[]; padding=False
    for x,y in pts:
        c=tuple(rows[y][x*3:x*3+3])
        if c==WHITE: padding=True; continue
        if padding: raise ValueError("non-contiguous data")
        if c==BLACK: bit=0
        elif c==RED: bit=1
        else: raise ValueError("invalid bit pixel")
        for px,py in orbit(x,y,size):
            if tuple(rows[py][px*3:px*3+3])!=c: raise ValueError("mirror mismatch")
        out.append(bit)
    if len(out)%8: raise ValueError("bit count not byte aligned")
    return bytes(sum(out[i+j]<<(7-j) for j in range(8)) for i in range(0,len(out),8))
def main():
    p=argparse.ArgumentParser(); s=p.add_subparsers(dest="cmd",required=True)
    for name in ("encode","decode"):
        q=s.add_parser(name); q.add_argument("input",type=Path); q.add_argument("output",type=Path)
    a=p.parse_args(); raw=a.input.read_bytes()
    a.output.write_bytes(render(raw) if a.cmd=="encode" else decode_png(raw))
if __name__=="__main__": main()
