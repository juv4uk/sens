import sys,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]; sys.path.insert(0,str(ROOT/"scripts"))
from sens_ua_tricolor import render,decode_png,read_png,geometry,orbit,BLACK,RED,WHITE,bits_of
class DynamicBinaryOrnamentTests(unittest.TestCase):
 def test_size_tracks_program_length(self):
  sizes=[]
  for n in (1,4,20,100,1024):
   data=bytes((i*37)&255 for i in range(n)); png=render(data); size,_=read_png(png)
   sizes.append(size); self.assertEqual(decode_png(png),data)
  self.assertEqual(sizes,sorted(set(sizes)))
 def test_real_sens_fixtures_round_trip(self):
  for p in (ROOT/"examples/migrated/smoke-atom.sens",ROOT/"examples/binary/d7-first-program.sens"):
   data=p.read_bytes(); self.assertEqual(decode_png(render(data)),data)
 def test_one_bit_maps_to_one_pixel(self):
  self.assertEqual(len(bits_of(b"\x80")),8)
 def test_mirror_sectors_cover_full_square(self):
  for count in (1,8,32,160,800):
   size,pts=geometry(count); covered=set()
   for x,y in pts: covered.update(orbit(x,y,size))
   self.assertEqual(covered,{(x,y) for y in range(size) for x in range(size)})
 def test_palette(self):
  size,rows=read_png(render(b"\x00\xff"))
  colors={tuple(r[x:x+3]) for r in rows for x in range(0,len(r),3)}
  self.assertTrue(colors<={BLACK,RED,WHITE})
