// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "./LendingGroth16Verifier.sol";

/// @title LendingPool
/// @notice Privacy-preserving DeFi lending pool upgraded from `tedu_lending`.
/// @dev Combines tiered collateral risk control (NONE 150% / PREMIUM 110%),
///      per-user nonce replay protection, and on-chain BN254 Groth16 verification.
contract LendingPool {
    uint256 public constant RATE_NONE = 150; // 150% 匿名借贷最低抵押率
    uint256 public constant RATE_PREMIUM = 110; // 110% ZK 隐私资质认证最低抵押率
    uint256 public constant MIN_PREMIUM_THRESHOLD = 100; // 链下隐私资产最低门槛

    struct UserAccount {
        uint256 collateralAmount; // 存入的保证金 (HSK)
        uint256 borrowedAmount; // 已借出的资产 (USDC)
        uint64 nonce; // 防重放递增计数器
        bool exists;
    }

    uint256 public totalLiquidity;
    LendingGroth16Verifier public immutable verifier;
    mapping(address => UserAccount) public users;

    event AccountCreated(address indexed user, uint256 collateral);
    event CollateralDeposited(address indexed user, uint256 amount, uint256 newCollateral);
    event Borrowed(address indexed user, uint256 amount, string tier, uint64 newNonce);
    event Repaid(address indexed user, uint256 amount, uint256 remainingDebt);

    error AccountNotFound();
    error InvalidAmount();
    error InvalidZkProof();
    error InsufficientCollateral();
    error InsufficientLiquidity();

    constructor(uint256 initialLiquidity, address verifierAddress) {
        totalLiquidity = initialLiquidity;
        verifier = LendingGroth16Verifier(verifierAddress);
    }

    /// @notice 为调用者开户或追加保证金
    function depositCollateral(uint256 collateral) external {
        if (collateral == 0) revert InvalidAmount();
        UserAccount storage account = users[msg.sender];
        if (!account.exists) {
            account.exists = true;
            account.collateralAmount = collateral;
            account.borrowedAmount = 0;
            account.nonce = 0;
            emit AccountCreated(msg.sender, collateral);
        } else {
            account.collateralAmount += collateral;
            emit CollateralDeposited(msg.sender, collateral, account.collateralAmount);
        }
    }

    /// @notice ZK-PREMIUM 通道借款：链上验证 Groth16 证明，无需披露真实链下资产即可享受 110% 低抵押率
    function borrowWithZkProof(
        uint256 borrowAmount,
        uint256[2] calldata a,
        uint256[2][2] calldata b,
        uint256[2] calldata c
    ) external {
        if (borrowAmount == 0) revert InvalidAmount();

        UserAccount storage account = users[msg.sender];
        if (!account.exists) revert AccountNotFound();

        // 1. 构造链上强绑定公开输入: [min_threshold, current_nonce, borrow_amount]
        //    如果黑客重放旧证明，account.nonce 已自增，ecPairing 必然失败！
        //    如果黑客篡改 borrowAmount，与电路约束不匹配，ecPairing 必然失败！
        uint256[3] memory publicInputs = [
            MIN_PREMIUM_THRESHOLD,
            uint256(account.nonce),
            borrowAmount
        ];

        bool ok = verifier.verifyProof(a, b, c, publicInputs);
        if (!ok) revert InvalidZkProof();

        // 2. 金融风控线检查（110% 抵押率）
        uint256 expectedTotalBorrow = account.borrowedAmount + borrowAmount;
        if (account.collateralAmount * 100 < expectedTotalBorrow * RATE_PREMIUM) {
            revert InsufficientCollateral();
        }
        if (totalLiquidity < borrowAmount) revert InsufficientLiquidity();

        // 3. 状态变更 & Nonce 自增防重放
        totalLiquidity -= borrowAmount;
        account.borrowedAmount = expectedTotalBorrow;
        account.nonce += 1;

        emit Borrowed(msg.sender, borrowAmount, "PREMIUM", account.nonce);
    }

    /// @notice 匿名标准通道借款：无需 ZK 证明，执行 150% 抵押率风控
    function borrowStandard(uint256 borrowAmount) external {
        if (borrowAmount == 0) revert InvalidAmount();

        UserAccount storage account = users[msg.sender];
        if (!account.exists) revert AccountNotFound();

        uint256 expectedTotalBorrow = account.borrowedAmount + borrowAmount;
        if (account.collateralAmount * 100 < expectedTotalBorrow * RATE_NONE) {
            revert InsufficientCollateral();
        }
        if (totalLiquidity < borrowAmount) revert InsufficientLiquidity();

        totalLiquidity -= borrowAmount;
        account.borrowedAmount = expectedTotalBorrow;
        account.nonce += 1;

        emit Borrowed(msg.sender, borrowAmount, "NONE", account.nonce);
    }

    /// @notice 还款并恢复资金池流动性
    function repay(uint256 amount) external {
        if (amount == 0) revert InvalidAmount();
        UserAccount storage account = users[msg.sender];
        if (!account.exists) revert AccountNotFound();

        uint256 actualRepay = amount > account.borrowedAmount ? account.borrowedAmount : amount;
        account.borrowedAmount -= actualRepay;
        totalLiquidity += actualRepay;

        emit Repaid(msg.sender, actualRepay, account.borrowedAmount);
    }

    function getAccount(address user) external view returns (UserAccount memory) {
        return users[user];
    }
}
