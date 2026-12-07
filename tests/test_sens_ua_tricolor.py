import sys, unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]; sys.path.insert(0,str(ROOT/"scripts"))
from sens_ua_tricolor import BLACK,RED,WHITE,HEADER_TRITS,TRITS_PER_BYTE,encode_trits,decode_trits,render,decode_png,read_png,geometry,orbit,encode_sorn,decode_sorn,pack_trits,unpack_trits
class SENSOrnamentTritTests(unittest.TestCase):
 def test_each_byte_is_six_base3_trits(self):
  for value in range(256):
   trits=encode_trits(bytes([value])); self.assertEqual(len(trits),HEADER_TRITS+TRITS_PER_BYTE); self.assertTrue(set(trits)<={0,1,2}); self.assertEqual(decode_trits(trits),bytes([value]))
 def test_18_trit_header_stores_byte_length(self):
  payload=bytes(range(100)); trits=encode_trits(payload); n=0
  for t in trits[:HEADER_TRITS]: n=n*3+t
  self.assertEqual(n,len(payload))
 def test_dynamic_dimensions_and_round_trip(self):
  sizes=[]
  for length in (0,1,4,20,100,1024):
   data=bytes((i*37)&255 for i in range(length)); png=render(data); size,_=read_png(png); sizes.append(size); self.assertEqual(decode_png(png),data)
  self.assertEqual(sizes,sorted(set(sizes)))
 def test_real_sens_files_round_trip(self):
  for p in (ROOT/"examples/migrated/smoke-atom.sens",ROOT/"examples/binary/d7-first-program.sens"):
   data=p.read_bytes(); self.assertEqual(decode_png(render(data)),data)
 def test_eight_mirror_sectors_cover_raster(self):
  for count in (1,18,42,138,1000):
   size,pts=geometry(count); covered=set()
   for x,y in pts: covered.update(orbit(x,y,size))
   self.assertEqual(covered,{(x,y) for y in range(size) for x in range(size)})
 def test_all_three_trits_appear_as_exact_palette(self):
  data=bytes(range(256)); png=render(data); _,rows=read_png(png)
  colors={tuple(r[x:x+3]) for r in rows for x in range(0,len(r),3)}
  self.assertEqual(colors,{BLACK,RED,WHITE}); self.assertEqual(decode_png(png),data)
 def test_white_trit_is_data_not_only_padding(self):
  data=b"\xf2"; self.assertIn(2,encode_trits(data)); self.assertEqual(decode_png(render(data)),data)
 def test_native_sorn_is_compact_and_round_trips(self):
  for length in (0,1,4,20,100,1024):
   data=bytes((i*73)&255 for i in range(length))
   encoded=encode_sorn(data)
   self.assertEqual(decode_sorn(encoded),data)
   self.assertLess(len(encoded),len(render(data)))
 def test_sorn_trit_packing_round_trip_and_validation(self):
  for count in range(1,80):
   trits=[(i*2+count)%3 for i in range(count)]
   self.assertEqual(unpack_trits(pack_trits(trits),count),trits)
  with self.assertRaises(ValueError): unpack_trits(b"\\xff",5)
 def test_no_png_metadata_chunks(self):
  png=render(b"SENS"); pos=8; kinds=[]
  while pos<len(png):
   n=int.from_bytes(png[pos:pos+4],"big"); kinds.append(png[pos+4:pos+8]); pos+=n+12
  self.assertEqual(kinds,[b"IHDR",b"IDAT",b"IEND"])
if __name__=="__main__": unittest.main()
