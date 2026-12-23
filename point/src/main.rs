use ark_bn254::{G1Affine, Fr}; // Fr 是标量域（有限域），G1Affine 是椭圆曲线群G1，G1常用，G2、GT没有暴露，需要时再引入
use ark_ec::AffineRepr;        // 引入这个特征（Trait）才能使用点的生成元和乘法
use ark_ec::CurveGroup;        // 把曲线群特征引入作用域，标量乘法算法之后点的坐标实际在投影坐标系下，需要通过.into_affine()转回仿射坐标系（与点的初始形式一致）
use ark_ff::PrimeField;        // 处理有限域元素转换成普通的大整数，.into_bigint()在内存形式上把有限域/椭圆曲线上点的坐标转换成普通的大整数
use ark_ff::BigInteger;        // 使用.to_bytes_be()把x86架构CPU中保存的256bit大整数（小端序）转成以太坊EVM虚拟机处理的大端序字节数组


fn main() {
    println!("--- 欢迎来到椭圆曲线的微观世界 ---");

    // 1. 获取 G1 曲线的【生成元】（Generator）
    // 生成元就像是数字里面的 "1"。椭圆曲线上所有的其他点，都可以通过这个点不断累加得到。
    let g1_generator = G1Affine::generator();
    
    // 我们来看看这个标准生成元在仿射坐标系下的 (x, y) 坐标到底是多少
    println!("G1 生成元的坐标："); //x86架构CPU中为方便取模，有限域和椭圆曲线点的表示实际是采用蒙哥马利按位表示的256bit串
    println!("X: {}", g1_generator.x); //println!("{}",value) 输出结果自动将数据的内存格式转化为十进制串
    println!("Y: {}", g1_generator.y);
    println!("X: {:?}", g1_generator.x); //println!("{:?}",value) 直接输出内存结果（其实已经做了方便人类阅读的转换：x86架构CPU中保存的[u64,4]格式，4个64bit的十进制整数）
    println!("Y: {:?}", g1_generator.y);
    println!("--------------------------------------");

    // 2. 创建一个标量（我们要乘以的系数，比如高中数学向量里的 k * 向量A）
    // 我们创建一个数字：3
    let k = Fr::from(3u64);

    // 3. 执行【标量乘法】：让生成元乘以 3 (即 g1_generator + g1_generator + g1_generator)
    // 注意：在密码学库中，Affine（仿射）点不能直接做乘法，必须先转成更适合计算的 Projective（投影）点，
    // 算完之后，再通过 into_affine() 转回我们看得懂的 (x, y) 坐标。
    let result_projective = g1_generator * k;
    let result_affine = result_projective.into_affine();

    println!("生成元乘以 3 之后的坐标：");
    println!("新 X: {}", result_affine.x); //输出结果为十进制数
    println!("新 Y: {}", result_affine.y);
    println!("新 X: {:?}", result_affine.x); //输出结果为4个 64bit的十进制整数，从低到高（小端序）排列
    println!("新 Y: {:?}", result_affine.y);
    println!("--------------------------------------");

    // 4. 为了让以太坊 EVM 认识这两个大数，我们需要把新坐标的 X 和 Y 变成大端序（Big-Endian）的 Hex 字符串
    // into_bigint() 把有限域元素转成普通的 256位大整数，然后 to_bytes_be() 转成大端序字节数组
    let x_bytes = result_affine.x.into_bigint().to_bytes_be();
    let y_bytes = result_affine.y.into_bigint().to_bytes_be();

    println!("即将送往以太坊 EVM 的大端序 Hex 数据：");
    println!("cast_X = 0x{}", hex::encode(x_bytes)); //表示形式换位十六进制字节表示
    println!("cast_Y = 0x{}", hex::encode(y_bytes));
}

// 提示：为了让 hex::encode 正常工作，你可以在 Cargo.toml 的 [dependencies] 里加上 hex = "0.4.3"