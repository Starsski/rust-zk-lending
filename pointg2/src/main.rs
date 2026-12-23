use ark_bn254::{G2Affine, Fr}; // 🌟 引入 G2Affine
use ark_ec::AffineRepr;        
use ark_ec::CurveGroup;        
use ark_ff::PrimeField;        
use ark_ff::BigInteger;        

fn main() {
    println!("--- 欢迎来到 G2 椭圆曲线的复数扩张世界 ---");

    // 1. 获取 G2 曲线的【标准生成元】
    let g2_generator = G2Affine::generator();
    
    // 2. 观察 G2 生成元的原始 X 坐标和 Y 坐标
    // 这里的 .x 已经是复数结构体 (Fp2) 了，它包含两个字段：c0(实部) 和 c1(虚部)
    println!("G2 生成元的原始数值排布：");
    println!("X 坐标 -> 实部 c0: {}", g2_generator.x.c0);
    println!("X 坐标 -> 虚部 c1: {}", g2_generator.x.c1);
    println!("Y 坐标 -> 实部 c0: {}", g2_generator.y.c0);
    println!("Y 坐标 -> 虚部 c1: {}", g2_generator.y.c1);
    println!("--------------------------------------------------");


    // 3. 同样，我们让这个 G2 点乘以系数 3
    let k = Fr::from(3u64);
    let result_affine = (g2_generator * k).into_affine();

    println!("G2 点乘以 3 之后，各部分的十进制数值：");
    println!("新 X.c0(实): {}", result_affine.x.c0);
    println!("新 X.c1(虚): {}", result_affine.x.c1);
    println!("--------------------------------------------------");

    // 4. 【高能预警：按照以太坊 EVM 的规矩进行打包】
    // 以太坊预编译合约 0x08 (ecPairing) 强制规定：
    // G2 的坐标在内存里的十六进制排布顺序必须是：[ 虚部 c1, 实部 c0 ]
    
    let x_c0_bytes = result_affine.x.c0.into_bigint().to_bytes_be(); // 实部
    let x_c1_bytes = result_affine.x.c1.into_bigint().to_bytes_be(); // 虚部

    let y_c0_bytes = result_affine.y.c0.into_bigint().to_bytes_be(); // 实部
    let y_c1_bytes = result_affine.y.c1.into_bigint().to_bytes_be(); // 虚部

    println!("即将送往以太坊 EVM 的大端序 Hex（严格按照 [虚部, 实部] 颠倒对齐）：");
    println!("EVM_G2_X[0] (虚部 c1) = 0x{}", hex::encode(x_c1_bytes));
    println!("EVM_G2_X[1] (实部 c0) = 0x{}", hex::encode(x_c0_bytes));
    println!("EVM_G2_Y[0] (虚部 c1) = 0x{}", hex::encode(y_c1_bytes));
    println!("EVM_G2_Y[1] (实部 c0) = 0x{}", hex::encode(y_c0_bytes));
}