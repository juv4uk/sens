#!/usr/bin/env python3
"""D12 exact-ratio representation experiment; positive reduced n/d only.

Compares fixed k|(12-k), 2-bit tagged adaptive split (10 payload bits),
and concatenated Elias-gamma components. Then runs exact +,-,*,/ workloads
through each codec, rejecting any result that cannot be encoded in 12 bits.
This is research evidence, not a SENS numeric-law change.
"""
from fractions import Fraction
from math import gcd
from time import perf_counter
import json, platform, sys

WIDTH = 12
OPS = ("+", "-", "*", "/")
VECTORS = [
    (1, 3), (2, 5), (7, 12), (13, 17), (31, 7), (63, 64),
    (127, 255), (255, 127), (1023, 3), (3, 1023),
    (5, 11), (11, 5), (21, 34), (34, 21), (127, 9), (9, 127),
]

def canon(n, d):
    if d == 0: raise ZeroDivisionError
    if d < 0: n, d = -n, -d
    g = gcd(abs(n), d)
    return n // g, d // g

def gamma_bits(n):
    if n <= 0: return None
    b = n.bit_length()
    return "0" * (b - 1) + format(n, "b")

def gamma_decode(bits, pos):
    z = 0
    while pos < len(bits) and bits[pos] == "0":
        z += 1; pos += 1
    if pos + z >= len(bits): return None
    value = 1
    for c in bits[pos + 1:pos + z + 1]:
        value = value * 2 + (c == "1")
    return value, pos + z + 1

def fixed_encode(n, d, k):
    if n <= 0 or d <= 0 or n >= (1 << k) or d >= (1 << (WIDTH-k)): return None
    return (n << (WIDTH-k)) | d

def adaptive_encode(n, d):
    # 2-bit selector chooses one of 4 payload splits: 1+9, 3+7, 5+5, 7+3.
    for tag, k in enumerate((1, 3, 5, 7)):
        payload = fixed_encode(n, d, k) if n < (1 << k) and d < (1 << (10-k)) else None
        if payload is not None:
            return (tag << 10) | payload
    return None

def gamma_encode(n, d):
    bits = gamma_bits(n) + gamma_bits(d)
    if len(bits) > WIDTH: return None
    return int(bits, 2) if bits else None, len(bits)

def gamma_decode_pair(code, length):
    bits = format(code, "0%db" % length)
    first = gamma_decode(bits, 0)
    if first is None: return None
    second = gamma_decode(bits, first[1])
    if second is None or second[1] != length: return None
    return first[0], second[0]

def codecs():
    return {
        "fixed_5_7": lambda n,d: fixed_encode(n,d,5),
        "fixed_6_6": lambda n,d: fixed_encode(n,d,6),
        "fixed_7_5": lambda n,d: fixed_encode(n,d,7),
        "adaptive_2bit_tag": adaptive_encode,
        "elias_gamma_concat": lambda n,d: gamma_encode(n,d),
    }

def encodable(name, n, d):
    n,d = canon(n,d)
    if n <= 0: return False
    e = codecs()[name](n,d)
    return e is not None

def operate(op, a, b):
    an, ad = a; bn, bd = b
    if op == "+": return canon(an*bd + bn*ad, ad*bd)
    if op == "-": return canon(an*bd - bn*ad, ad*bd)
    if op == "*": return canon(an*bn, ad*bd)
    if bn == 0: raise ZeroDivisionError
    return canon(an*bd, ad*bn)

def main():
    print("D12_RATIO_BENCHMARK_V1")
    print("scope=positive_reduced_rationals; signed_zero_and_negative_encoding=not_in_scope")
    print("runner_python=%s platform=%s" % (sys.version.split()[0], platform.platform()))
    print("width_bits=12")
    print("one_third_elias_gamma_bits=%s+%s=%s" % (len(gamma_bits(1)), len(gamma_bits(3)), len(gamma_bits(1))+len(gamma_bits(3))))
    rows=[]
    # Exhaustive count of distinct reduced positive fractions per fixed split.
    for k in range(1, WIDTH):
        count=0
        for n in range(1, 1<<k):
            for d in range(1, 1<<(WIDTH-k)):
                if gcd(n,d)==1: count+=1
        rows.append(("fixed_%d_%d"%(k,WIDTH-k), count))
    print("EXHAUSTIVE_FIXED_SPLITS")
    for name,count in rows: print("%s=%d" % (name,count))
    # Exhaustively enumerate all 4096 words for each variable codec and count valid unique decodes.
    adaptive=set()
    for code in range(1<<WIDTH):
        tag=code>>10; k=(1,3,5,7)[tag]
        mask=(1<<(10-k))-1
        n=(code>> (10-k)) & ((1<<k)-1)
        d=code & mask
        if n and d and gcd(n,d)==1: adaptive.add((n,d))
    gamma=set()
    # Gamma is variable-length; leading zero padding is not part of the code.
    for length in range(2, WIDTH+1):
        for code in range(1<<(length-1), 1<<length):
            pair=gamma_decode_pair(code,length)
            if pair and pair[0]>0 and pair[1]>0 and gcd(*pair)==1:
                gamma.add(pair)
    print("VARIABLE_CODE_COUNTS")
    print("adaptive_2bit_tag=%d" % len(adaptive))
    print("elias_gamma_concat=%d" % len(gamma))
    print("elias_gamma_decode_1_3=%s" % (gamma_bits(1)+gamma_bits(3)))
    # Arithmetic correctness and throughput: repeated exact operations, codec admission
    iterations=30000
    print("ARITHMETIC iterations=%d vectors=%d operations=%s" % (iterations,len(VECTORS),",".join(OPS)))
    for name in codecs():
        valid=0; rejected=0; checksum=0
        start=perf_counter()
        for i in range(iterations):
            a=VECTORS[i % len(VECTORS)]
            b=VECTORS[(i*7+3) % len(VECTORS)]
            for op in OPS:
                try: result=operate(op,a,b)
                except ZeroDivisionError: continue
                n,d=result
                if n > 0 and encodable(name,n,d):
                    valid+=1; checksum=(checksum + n*31 + d) & 0xffffffff
                else: rejected+=1
        elapsed=perf_counter()-start
        print("codec=%s elapsed_s=%.6f ops_s=%.1f accepted=%d rejected=%d checksum=%u" %
              (name,elapsed,(iterations*len(OPS))/elapsed,valid,rejected,checksum))
    # Exactness oracle over every pair of test vectors and all four operations.
    checks=0
    for a in VECTORS:
        for b in VECTORS:
            for op in OPS:
                try: got=operate(op,a,b)
                except ZeroDivisionError: continue
                assert Fraction(*got) == ({"+" : Fraction(*a)+Fraction(*b),
                    "-" : Fraction(*a)-Fraction(*b),
                    "*" : Fraction(*a)*Fraction(*b),
                    "/" : Fraction(*a)/Fraction(*b)}[op])
                checks+=1
    print("EXACT_ARITHMETIC_ORACLE_CHECKS=%d PASS" % checks)
    print("NOTE=timings include exact gcd/reduction and codec admission; Python microbenchmark, not SENS runtime")
if __name__ == "__main__": main()
