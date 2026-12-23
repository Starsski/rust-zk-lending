// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "forge-std/Script.sol";
import "../src/Verifier.sol";

contract NewdataTestScript is Script {
    function run() external {
        // 1. 自动化管线：精准读取全新的 proof_new.json
        string memory json = vm.readFile("./data/proof_new.json");
        uint256[] memory a = vm.parseJsonUintArray(json, ".a");
        uint256[] memory c = vm.parseJsonUintArray(json, ".c");
        uint256[] memory inputs = vm.parseJsonUintArray(json, ".inputs");

        uint256[2] memory a_fixed = [a[0], a[1]];
        uint256[2] memory c_fixed = [c[0], c[1]];
        
        // G2点继续用一组Mock数据顶上
        uint256[2][2] memory b_fixed = [
            [uint256(0x99), 0x88], [uint256(0x77), 0x66]
        ];

        // 2. 锁定链上已经长眠的那个老地址（绝不重新 new 部署！）
        address deployedAddress = 0x5FbDB2315678afecb367f032d93F642f64180aa3;
        
        // 🌟 核心魔法：用高级语言给这个纯地址“包一层合约外壳”，让 Foundry 知道去哪里发交易
        Groth16Verifier verifier = Groth16Verifier(deployedAddress);

        // 3. 第一个账户先生拿着他的私钥，再次登场
        uint256 deployerPrivateKey = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
        
        // 开启喊话！Foundry 开始用该私钥对后续的合约调用进行“签名并录制”
        vm.startBroadcast(deployerPrivateKey);

        console.log("---------------------------------------------------------");
        console.log("Sending NEW data payload to deployed contract...");
        console.log("Target Contract Address:", address(verifier));

        // 🌟 纯调用交易：直接向链上常驻的老地址发射新参数
        bool result = verifier.verifyProof(a_fixed, b_fixed, c_fixed, inputs);
        
        console.log("New Call Result from On-chain Verifier:", result ? "TRUE" : "FALSE");
        console.log("---------------------------------------------------------");

        // 录制结束，Foundry 将此调用打包成一条标准的以太坊 Transaction 砸向 Anvil
        vm.stopBroadcast();
    }
}