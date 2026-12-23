// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "forge-std/Test.sol";
import "../src/LendingGroth16Verifier.sol";
import "../src/LendingPool.sol";

contract LendingPoolTest is Test {
    LendingGroth16Verifier verifier;
    LendingPool pool;
    address yaodd = address(0xA11CE);

    function setUp() public {
        verifier = new LendingGroth16Verifier();
        pool = new LendingPool(1_000_000, address(verifier));

        // 模拟 tedu_lending：用户 yaodd 存入 120 保证金开户
        vm.prank(yaodd);
        pool.depositCollateral(120);
    }

    function _loadProof(string memory path)
        internal
        view
        returns (
            uint256[2] memory a,
            uint256[2][2] memory b,
            uint256[2] memory c,
            uint256[3] memory inputs
        )
    {
        string memory json = vm.readFile(path);

        uint256[] memory aArr = vm.parseJsonUintArray(json, ".a");
        uint256[] memory b0Arr = vm.parseJsonUintArray(json, ".b[0]");
        uint256[] memory b1Arr = vm.parseJsonUintArray(json, ".b[1]");
        uint256[] memory cArr = vm.parseJsonUintArray(json, ".c");
        uint256[] memory inArr = vm.parseJsonUintArray(json, ".inputs");

        a = [aArr[0], aArr[1]];
        b = [[b0Arr[0], b0Arr[1]], [b1Arr[0], b1Arr[1]]];
        c = [cArr[0], cArr[1]];
        inputs = [inArr[0], inArr[1], inArr[2]];
    }

    /// @notice 场景一 + 二 + 三：完整复刻 tedu_lending 三大场景（正常借款 -> 重放攻击拦截 -> Nonce 更新后二次借款）
    function test_FullZkLendingPipelineAndReplayProtection() public {
        (uint256[2] memory a0, uint256[2][2] memory b0, uint256[2] memory c0, uint256[3] memory in0) =
            _loadProof("./data/lending_proof_nonce0.json");
        assertEq(in0[0], 100);
        assertEq(in0[1], 0);
        assertEq(in0[2], 50);

        // --- 场景一：yaodd 使用 Nonce=0 的真实 Groth16 证明借款 50 USDC ---
        vm.prank(yaodd);
        pool.borrowWithZkProof(50, a0, b0, c0);

        LendingPool.UserAccount memory acc1 = pool.getAccount(yaodd);
        assertEq(acc1.borrowedAmount, 50);
        assertEq(acc1.nonce, 1);
        assertEq(pool.totalLiquidity(), 999_950);
        console.log("[Scenario 1 PASS] ZK-PREMIUM borrow #1 succeeded (50 USDC, nonce 0 -> 1)");

        // --- 场景二：黑客截获 proof_nonce0 尝试重放攻击，必然被链上 ecPairing 拒绝 ---
        vm.prank(yaodd);
        vm.expectRevert(LendingPool.InvalidZkProof.selector);
        pool.borrowWithZkProof(50, a0, b0, c0);
        console.log("[Scenario 2 PASS] Replay attack with stale nonce=0 proof blocked!");

        // --- 场景三：yaodd 使用更新后的 Nonce=1 证明进行第二次正常借款 50 USDC ---
        (uint256[2] memory a1, uint256[2][2] memory b1, uint256[2] memory c1,) =
            _loadProof("./data/lending_proof_nonce1.json");

        vm.prank(yaodd);
        pool.borrowWithZkProof(50, a1, b1, c1);

        LendingPool.UserAccount memory acc2 = pool.getAccount(yaodd);
        assertEq(acc2.borrowedAmount, 100); // 120 / 100 = 120% >= 110%
        assertEq(acc2.nonce, 2);
        assertEq(pool.totalLiquidity(), 999_900);
        console.log("[Scenario 3 PASS] ZK-PREMIUM borrow #2 succeeded (total 100 USDC, nonce 1 -> 2)");
    }

    /// @notice 场景四：篡改借款金额攻击（拿着 50 的证明试图借 60）必然被拒绝
    function test_TamperedBorrowAmountRejected() public {
        (uint256[2] memory a0, uint256[2][2] memory b0, uint256[2] memory c0,) =
            _loadProof("./data/lending_proof_nonce0.json");

        vm.prank(yaodd);
        vm.expectRevert(LendingPool.InvalidZkProof.selector);
        pool.borrowWithZkProof(60, a0, b0, c0);
    }

    /// @notice 场景五：匿名标准通道 (NONE 150%) 对比测试 —— 120 抵押最多借 80，借 90 触发风控拒绝
    function test_StandardTierRiskControl() public {
        vm.startPrank(yaodd);
        pool.borrowStandard(80); // 120 / 80 = 150% -> PASS
        assertEq(pool.getAccount(yaodd).borrowedAmount, 80);

        vm.expectRevert(LendingPool.InsufficientCollateral.selector);
        pool.borrowStandard(10); // 120 / 90 = 133% < 150% -> REVERT

        pool.repay(80);
        assertEq(pool.getAccount(yaodd).borrowedAmount, 0);
        assertEq(pool.totalLiquidity(), 1_000_000);
        vm.stopPrank();
    }
}
