// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "forge-std/Script.sol";
import "../src/LendingGroth16Verifier.sol";
import "../src/LendingPool.sol";

/// @notice 一键部署 ZK-Lending 全链管道到 Anvil 并执行真实链上 Groth16 验证借款
contract DeployLendingScript is Script {
    function run() external {
        string memory json = vm.readFile("./data/lending_proof_nonce0.json");
        uint256[] memory aArr = vm.parseJsonUintArray(json, ".a");
        uint256[] memory b0Arr = vm.parseJsonUintArray(json, ".b[0]");
        uint256[] memory b1Arr = vm.parseJsonUintArray(json, ".b[1]");
        uint256[] memory cArr = vm.parseJsonUintArray(json, ".c");

        uint256[2] memory a = [aArr[0], aArr[1]];
        uint256[2][2] memory b = [[b0Arr[0], b0Arr[1]], [b1Arr[0], b1Arr[1]]];
        uint256[2] memory c = [cArr[0], cArr[1]];

        // Anvil 默认测试账户 #0 私钥（仅限本地测试网）
        uint256 deployerPrivateKey =
            0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;

        vm.startBroadcast(deployerPrivateKey);

        LendingGroth16Verifier verifier = new LendingGroth16Verifier();
        LendingPool pool = new LendingPool(1_000_000, address(verifier));

        console.log("LendingGroth16Verifier deployed at:", address(verifier));
        console.log("LendingPool deployed at:", address(pool));

        pool.depositCollateral(120);
        pool.borrowWithZkProof(50, a, b, c);

        LendingPool.UserAccount memory acc = pool.getAccount(vm.addr(deployerPrivateKey));
        console.log("On-chain ZK-PREMIUM borrow succeeded!");
        console.log("Borrowed USDC:", acc.borrowedAmount);
        console.log("Updated Nonce:", acc.nonce);

        vm.stopBroadcast();
    }
}
