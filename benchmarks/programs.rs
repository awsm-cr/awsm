// Ordinary programs for `compare.cr`. Each exported function takes about 1 to 30 ms.
use std::arch::wasm32::*;
use std::collections::{BTreeMap, HashMap};
fn sha(data: &[u8]) -> u32 {
    // block hash in the style of SHA-256
    let mut h = [
        0x6a09e667u32,
        0xbb67ae85,
        0x3c6ef372,
        0xa54ff53a,
        0x510e527f,
        0x9b05688c,
        0x1f83d9ab,
        0x5be0cd19,
    ];
    for b in data.chunks_exact(64) {
        let mut w = [0u32; 64];
        for i in 0..16 {
            w[i] = u32::from_be_bytes([b[4 * i], b[4 * i + 1], b[4 * i + 2], b[4 * i + 3]]);
        }
        for i in 16..64 {
            let s0 = w[i - 15].rotate_right(7) ^ w[i - 15].rotate_right(18) ^ (w[i - 15] >> 3);
            let s1 = w[i - 2].rotate_right(17) ^ w[i - 2].rotate_right(19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16]
                .wrapping_add(s0)
                .wrapping_add(w[i - 7])
                .wrapping_add(s1);
        }
        let mut v = h;
        for i in 0..64 {
            let t = v[7]
                .wrapping_add(v[4].rotate_right(6) ^ v[4].rotate_right(11) ^ v[4].rotate_right(25))
                .wrapping_add((v[4] & v[5]) ^ (!v[4] & v[6]))
                .wrapping_add(w[i]);
            let u = (v[0].rotate_right(2) ^ v[0].rotate_right(13) ^ v[0].rotate_right(22))
                .wrapping_add((v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2]));
            v = [
                t.wrapping_add(u),
                v[0],
                v[1],
                v[2],
                v[3].wrapping_add(t),
                v[4],
                v[5],
                v[6],
            ];
        }
        for i in 0..8 {
            h[i] = h[i].wrapping_add(v[i]);
        }
    }
    h[0]
}
#[no_mangle]
pub extern "C" fn hash() -> u32 {
    let d: Vec<u8> = (0..1u32 << 20)
        .map(|i| (i.wrapping_mul(2654435761) >> 24) as u8)
        .collect();
    let mut r = 0;
    for _ in 0..8 {
        r ^= sha(&d).rotate_left(1);
    }
    r
}
#[no_mangle]
pub extern "C" fn sort() -> u32 {
    let mut x = 1u32;
    let mut v: Vec<u32> = (0..400_000)
        .map(|_| {
            x ^= x << 13;
            x ^= x >> 17;
            x ^= x << 5;
            x
        })
        .collect();
    v.sort();
    v[1000]
}
#[no_mangle]
pub extern "C" fn maps() -> u32 {
    let mut x = 1u32;
    let mut b = BTreeMap::new();
    let mut h = HashMap::new();
    for i in 0..60_000u32 {
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        b.insert(x, i);
        *h.entry(x % 5000).or_insert(0u32) += 1;
    }
    b.range(1000..)
        .take(20000)
        .map(|(k, v)| k ^ v)
        .fold(0, |a, c| a ^ c)
        ^ h[&7]
}
#[no_mangle]
pub extern "C" fn matrix() -> f64 {
    let n = 160;
    let a: Vec<Vec<f64>> = (0..n)
        .map(|i| (0..n).map(|j| (i * j % 7) as f64).collect())
        .collect();
    let mut c = vec![vec![0.0; n]; n];
    for i in 0..n {
        for j in 0..n {
            let mut s = 0.0;
            for k in 0..n {
                s += a[i][k] * a[k][j];
            }
            c[i][j] = s;
        }
    }
    c[3][5]
}
#[no_mangle]
pub extern "C" fn text() -> u32 {
    let s: String = (0..40_000)
        .map(|i| format!("{} item{} ,", i, i * 7))
        .collect();
    s.split(',')
        .filter_map(|p| p.split_whitespace().next()?.parse::<u32>().ok())
        .fold(0, |a, c| a.wrapping_add(c))
}
trait Shape {
    fn area(&self) -> u32;
}
struct A(u32);
struct B(u32);
struct C(u32);
impl Shape for A {
    fn area(&self) -> u32 {
        self.0
    }
}
impl Shape for B {
    fn area(&self) -> u32 {
        self.0 * 2
    }
}
impl Shape for C {
    fn area(&self) -> u32 {
        self.0 ^ 3
    }
}
#[no_mangle]
pub extern "C" fn dynamic() -> u32 {
    let v: Vec<Box<dyn Shape>> = (0..1000u32)
        .map(|i| match i % 3 {
            0 => Box::new(A(i)) as Box<dyn Shape>,
            1 => Box::new(B(i)),
            _ => Box::new(C(i)),
        })
        .collect();
    let mut t = 0u32;
    for _ in 0..10_000 {
        for s in &v {
            t = t.wrapping_add(s.area());
        }
    }
    t
}

#[no_mangle]
pub extern "C" fn nbody() -> f64 {
    let mut p: Vec<[f64; 7]> = (0..8)
        .map(|i| {
            let i = i as f64;
            [
                i,
                i * 0.5 + 1.0,
                3.0 - i,
                0.01 * i,
                0.02,
                -0.01 * i,
                1.0 + i,
            ]
        })
        .collect();
    for _ in 0..20_000 {
        for i in 0..8 {
            for j in i + 1..8 {
                let (a, b) = p.split_at_mut(j);
                let (a, b) = (&mut a[i], &mut b[0]);
                let d = [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
                let r = d[0] * d[0] + d[1] * d[1] + d[2] * d[2] + 0.01;
                let m = 0.001 / (r * r.sqrt());
                for k in 0..3 {
                    a[3 + k] -= d[k] * b[6] * m;
                    b[3 + k] += d[k] * a[6] * m;
                }
            }
        }
        for b in p.iter_mut() {
            for k in 0..3 {
                b[k] += 0.001 * b[3 + k];
            }
        }
    }
    p[0][0]
}

#[no_mangle]
#[target_feature(enable = "simd128")]
pub unsafe extern "C" fn vectors() -> f32 {
    let a: Vec<f32> = (0..65_536).map(|i| (i % 17) as f32).collect();
    let b: Vec<u8> = (0..262_144u32).map(|i| (i * 7) as u8).collect();
    let mut t = 0.0;
    for _ in 0..40 {
        let mut s = f32x4_splat(0.0);
        for c in a.chunks_exact(4) {
            let v = v128_load(c.as_ptr() as *const v128);
            s = f32x4_add(s, f32x4_mul(v, v));
        }
        let mut n = u32x4_splat(0);
        for c in b.chunks_exact(16) {
            let v = v128_load(c.as_ptr() as *const v128);
            let hit = v128_and(
                u8x16_lt(v, u8x16_splat(100)),
                u8x16_shuffle::<0, 4, 8, 12, 1, 5, 9, 13, 2, 6, 10, 14, 3, 7, 11, 15>(v, v),
            );
            n = u32x4_add(
                n,
                u32x4_extadd_pairwise_u16x8(u16x8_extadd_pairwise_u8x16(hit)),
            );
        }
        t += f32x4_extract_lane::<0>(s)
            + f32x4_extract_lane::<1>(s)
            + (u32x4_extract_lane::<0>(n) ^ u32x4_extract_lane::<3>(n)) as f32;
    }
    t
}

#[no_mangle]
pub extern "C" fn bytecode() -> u64 {
    // A small virtual machine that adds up a Collatz sequence.
    #[derive(Clone, Copy)]
    enum Op {
        Odd(usize),
        Half,
        Triple,
        Count,
        Jump(usize),
        Done,
    }
    let code = [
        Op::Done,
        Op::Odd(5),
        Op::Half,
        Op::Count,
        Op::Jump(1),
        Op::Triple,
        Op::Count,
        Op::Jump(1),
    ];
    let mut total = 0;
    for start in 1..20_000u64 {
        let (mut x, mut pc) = (start, 1);
        while x != 1 {
            match code[pc] {
                Op::Odd(to) => pc = if x & 1 == 1 { to } else { pc + 1 },
                Op::Half => {
                    x /= 2;
                    pc += 1
                }
                Op::Triple => {
                    x = 3 * x + 1;
                    pc += 1
                }
                Op::Count => {
                    total += 1;
                    pc += 1
                }
                Op::Jump(to) => pc = to,
                Op::Done => break,
            }
        }
    }
    total
}
