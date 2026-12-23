// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "forge-std/Script.sol";
import "../src/Verifier.sol";

contract DeployAndVerifyScript is Script {
    function run() external {
        // 1. 读取本地的 proof.json 数据（Script 中同样支持 vm 作弊码读取本地文件）
        string memory json = vm.readFile("./data/proof.json");
        uint256[] memory a = vm.parseJsonUintArray(json, ".a");
        uint256[] memory c = vm.parseJsonUintArray(json, ".c");
        uint256[] memory inputs = vm.parseJsonUintArray(json, ".inputs");

        uint256[2] memory a_fixed = [a[0], a[1]];
        uint256[2] memory c_fixed = [c[0], c[1]];
        uint256[2][2] memory b_fixed = [
            [0x1014772f57bb9742735191cd5dcfe4ebbc04156b6878a0a7c9824f32ffb66e85, 0x06064e784db10e9051e52826e192715e8d7e478cb09a5e0012defa0694fbc7f5],
            [0x021e2335f3354bb7922ffcc2f38d3323dd9453ac49b55441452aeaca147711b2, 0x058e1d5681b5b9e0074b0f9c8d2c68a069b920d74521e79765036d57666c5597]
        ];

        // 2. 开启真实的链上交易广播（使用 Anvil 的第一个默认账户）
        uint256 deployerPrivateKey = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
        vm.startBroadcast(deployerPrivateKey);

        // 🌟 真实部署：在 Anvil 链上创建 Groth16Verifier 实体
        Groth16Verifier verifier = new Groth16Verifier();
        console.log("Groth16Verifier deployed at:", address(verifier));

        // 🌟 真实调用：向 Anvil 节点发起一笔真实验证交易
        bool result = verifier.verifyProof(a_fixed, b_fixed, c_fixed, inputs);
        console.log("On-chain Verification Call Result:", result ? "TRUE" : "FALSE (As Expected)");

        vm.stopBroadcast();
    }
}