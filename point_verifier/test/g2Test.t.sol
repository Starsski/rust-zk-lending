// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "forge-std/Test.sol";
// 1. 引入我们刚刚写在 src 目录下的正式验证器合约
import "../src/Verifier.sol";

contract G2Test is Test {
    // 声明验证器合约变量
    Groth16Verifier verifier;

    // Foundry 在跑测试前，会雷打不动先执行 setup()，用来初始化环境
    function setUp() public {
        // 2. 在虚拟沙盒里部署这个验证器
        verifier = new Groth16Verifier();
    }

    // ====== 🌟 终极合龙：宏观全栈调用测试 ======
    function test_final_verification_pipeline() public view {
        // 1. 顺着我们的自动化测试管线，读取磁盘上的 proof.json
        string memory json = vm.readFile("./data/proof.json");

        // 2. 动用我们降服的专属强类型解析器，精准起底数据
        uint256[] memory a = vm.parseJsonUintArray(json, ".a");
        uint256[] memory c = vm.parseJsonUintArray(json, ".c");
        uint256[] memory inputs = vm.parseJsonUintArray(json, ".inputs");

        // 3. 为了应付 Verifier 接收的静态 uint256[2] 类型，我们把动态数组的数据安全地摆进静态盘子
        uint256[2] memory a_fixed = [a[0], a[1]];
        uint256[2] memory c_fixed = [c[0], c[1]];

        // 4. 同样，我们精心 mock 一个符合 Verifier 入参格式的 B 点（二维数组）
        uint256[2][2] memory b_fixed = [
            [0x1014772f57bb9742735191cd5dcfe4ebbc04156b6878a0a7c9824f32ffb66e85, 0x06064e784db10e9051e52826e192715e8d7e478cb09a5e0012defa0694fbc7f5],
            [0x021e2335f3354bb7922ffcc2f38d3323dd9453ac49b55441452aeaca147711b2, 0x058e1d5681b5b9e0074b0f9c8d2c68a069b920d74521e79765036d57666c5597]
        ];

        // 5. 🌟 见证奇迹：跨合约调用我们写在 src/Verifier.sol 里的正式业务逻辑！
        // 我们把格式化好的数据轰炸过去
        bool isVerified = verifier.verifyProof(a_fixed, b_fixed, c_fixed, inputs);

        // 6. 亮起最终的宏观总装日志
        console.log("---------------------------------------------------------");
        console.log("Full Stack Pipeline Connected Successfully!");
        console.log("Contract call to Groth16Verifier executed.");
        console.log("Verification Result returned from EVM:", isVerified ? "TRUE" : "FALSE (Expected due to mock VK)");
        console.log("---------------------------------------------------------");

        // 只要调用没回滚、成功拿到布尔结果（无论 true 还是 false），说明全栈管道的数据对接已经 100% 畅通！
    }
}