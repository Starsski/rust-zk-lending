# rust-zk-lending

> **Privacy-preserving on-chain lending protocol built with Rust, ZKP & EVM.**  
> **基于 Rust、零知识证明与 EVM 的隐私保护链上借贷协议。**

[![CI](https://github.com/Starsski/rust-zk-lending/actions/workflows/ci.yml/badge.svg)](https://github.com/Starsski/rust-zk-lending/actions/workflows/ci.yml)
![Rust](https://img.shields.io/badge/Rust-arkworks%20BN254-orange?logo=rust)
![Solidity](https://img.shields.io/badge/Solidity-0.8.28%20%7C%20Foundry-363636?logo=solidity)
![ZKP](https://img.shields.io/badge/ZKP-Groth16%20%7C%20EIP--197-blue)
![License: MIT](https://img.shields.io/badge/License-MIT-green)

一个从底层密码学到链上 DeFi 应用的全栈 **Rust (`arkworks`) + Solidity (`Foundry`)** 零知识证明借贷协议工程实现。

项目从 BN254 椭圆曲线 G1/G2 坐标编码与以太坊预编译合约对齐出发，完整构建了 **ZK-Lending 隐私借贷全链管道**：用户在链下使用 Rust 生成真实 Groth16 零知识证明，在不暴露链下真实资产的前提下，通过以太坊 `0x06`/`0x07`/`0x08` 预编译合约完成链上验证，解锁低抵押率（110%）借款，同时通过电路级 Nonce 与借款额度强绑定彻底阻断重放攻击与参数篡改。

---

## 架构总览

```mermaid
flowchart TB
    subgraph OffChain["1. Rust 链下密码学与 Prover 层"]
        direction LR
        Prover["<b>zk_lending_prover</b><br/>ark-groth16 R1CS 电路 & 证明生成"]
        Base["<b>point / pointg2</b><br/>BN254 G1 标量乘法 & G2 Fp2 [c1, c0] 大端序"]
    end

    subgraph Pipeline["2. 自动化产物管线"]
        direction LR
        Verifier["<b>LendingGroth16Verifier.sol</b><br/>真实 BN254 Verifying Key"]
        Proof["<b>data/lending_proof_nonce*.json</b><br/>Proof (A, B, C) + Public Inputs"]
    end

    subgraph OnChain["3. Foundry / EVM 链上验证与借贷层"]
        direction LR
        Pool["<b>LendingPool.sol</b><br/>分级抵押风控 + Nonce 防重放"]
        Precompile["<b>EVM 预编译合约</b><br/>0x06 ecAdd / 0x07 ecMul / 0x08 ecPairing"]
        Pool -->|"配对验证"| Precompile
    end

    OffChain -->|"导出验证合约 & 证明 JSON"| Pipeline
    Pipeline -->|"部署合约 & 提交链上校验"| OnChain

    classDef rustCore fill:#ffedd5,stroke:#c2410c,stroke-width:2px,color:#7c2d12
    classDef rustSub fill:#fff7ed,stroke:#ea580c,stroke-width:1.5px,color:#7c2d12
    classDef artifact fill:#f0f9ff,stroke:#0284c7,stroke-width:1.5px,color:#0c4a6e
    classDef evm fill:#f5f3ff,stroke:#7c3aed,stroke-width:1.5px,color:#4c1d95
    classDef precomp fill:#ecfdf5,stroke:#059669,stroke-width:1.5px,color:#064e3b

    class Prover rustCore
    class Base rustSub
    class Verifier,Proof artifact
    class Pool evm
    class Precompile precomp

    style OffChain fill:#fffaf5,stroke:#fdba74,stroke-width:1.5px,stroke-dasharray: 5 5,color:#9a3412
    style Pipeline fill:#f8fafc,stroke:#7dd3fc,stroke-width:1.5px,stroke-dasharray: 5 5,color:#0369a1
    style OnChain fill:#faf5ff,stroke:#c4b5fd,stroke-width:1.5px,stroke-dasharray: 5 5,color:#5b21b6
```

---

## 目录结构

```text
.
├── point/                         # [Rust] BN254 G1 生成元标量乘法与 EVM 大端序 Hex 编码
├── pointg2/                       # [Rust] BN254 G2 复数扩域 (Fp2) 点运算与 EIP-197 [c1, c0] 对齐
├── zk_lending_prover/             # [Rust] Groth16 隐私借贷资格电路、Prover 及合约/JSON 自动导出器
│   ├── Cargo.toml
│   └── src/main.rs
└── point_verifier/                # [Foundry] 链上验证器、隐私借贷池、测试套件与 Anvil 部署脚本
    ├── foundry.toml               # 开启 via_ir + optimizer + data/ 读取权限
    ├── src/
    │   ├── Verifier.sol               # 底层 Yul memory-safe 汇编 0x08 配对教学合约
    │   ├── LendingGroth16Verifier.sol # Rust 自动导出的真实 BN254 Groth16 链上验证合约
    │   └── LendingPool.sol            # 分级抵押 DeFi 借贷池 (NONE 150% / ZK-PREMIUM 110%)
    ├── test/
    │   ├── Counter.t.sol              # EVM 0x07 ecMul 与 Rust G1 运算精确一致性校验
    │   ├── g2Test.t.sol               # Proof JSON 读取与 0x08 配对管线联调测试
    │   └── LendingPool.t.sol          # ZK-Lending 全链路 5 场景测试（正常借款/重放拦截/篡改拦截/风控）
    ├── script/
    │   ├── DeployAndVerify.s.sol      # Anvil 基础验证器部署脚本
    │   ├── NewdataTest.s.sol          # 已部署合约新数据调用脚本
    │   └── DeployLending.s.sol        # Anvil 一键部署 ZK-Lending 并完成首笔真实链上借款
    └── data/
        ├── proof.json
        ├── proof_new.json
        ├── lending_proof_nonce0.json  # Nonce=0 真实 Groth16 证明
        └── lending_proof_nonce1.json  # Nonce=1 真实 Groth16 证明
```

---

## 核心技术亮点

### 1. 底层密码学与 EVM 内存对齐 (`point` & `pointg2`)
- **G1 坐标大端序对齐**：将 CPU 小端序蒙哥马利表示的 256-bit 有限域元素转换为 EVM 可直接读取的大端序 32-byte Hex，并在 `test/Counter.t.sol` 中通过调用 `0x07` (`ecMul`) 预编译合约完成逐比特一致性验证。
- **G2 扩域 `Fp2` 顺序处理**：严格遵循以太坊 EIP-197 规范，将 `ark-bn254` 中 `G2Affine` 的 `(c0, c1)` 重排为 `[c1(虚部), c0(实部)]`。

### 2. ZK-Lending R1CS 隐私电路 (`zk_lending_prover`)
电路 `LendingEligibilityCircuit` 在不泄露用户链下真实资产 `offchain_assets` 与私钥 `user_secret` 的前提下证明：
1. **偿付能力与防下溢范围证明**：证明 `surplus = offchain_assets - min_threshold`，并将 `surplus` 拆解为 32 个布尔位（`b_i * b_i = b_i` 且 $\sum b_i \cdot 2^i = \text{surplus}$），严格确保 `offchain_assets >= min_threshold`，杜绝有限域回绕作弊。
2. **防重放与防篡改绑定**：将公开输入 `[min_threshold, nonce, borrow_amount]` 绑定进乘法约束 `(user_secret + nonce) * (borrow_amount + 1) = binding_tag`，确保证明与当前账户 `nonce` 及本次借款额度唯一对应。

### 3. 链上分级风控借贷池 (`LendingPool.sol`)
- **双通道抵押率**：
  - `NONE`（匿名标准通道）：无需 ZK 证明，最低抵押率 **150%**（`borrowStandard`）。
  - `PREMIUM`（ZK 隐私认证通道）：通过 `LendingGroth16Verifier.verifyProof` 链上验证后，最低抵押率降至 **110%**（`borrowWithZkProof`）。
- **防重放机制**：每笔借款成功后账户 `nonce` 自动递增；黑客若重放旧证明，链上构造的 `publicInputs` 与旧证明不匹配，`0x08` (`ecPairing`) 直接返回失败并回滚交易。

---

## 快速开始

### 环境依赖
- [Rust & Cargo](https://rustup.rs/)
- [Foundry (`forge`, `anvil`, `cast`)](https://book.getfoundry.sh/getting-started/installation)

### 1. 克隆仓库
```bash
git clone https://github.com/Starsski/rust-zk-lending.git
cd rust-zk-lending
```

### 2. 运行 Rust 基础密码学示例
```bash
cargo run --manifest-path point/Cargo.toml
cargo run --manifest-path pointg2/Cargo.toml
```

### 3. 运行 Rust ZK-Lending Prover（重新生成 VK 合约与真实 Proof JSON）
```bash
cargo run --manifest-path zk_lending_prover/Cargo.toml
```
运行后将自动完成 BN254 Trusted Setup、本地验证，并刷新：
- `point_verifier/src/LendingGroth16Verifier.sol`
- `point_verifier/data/lending_proof_nonce0.json`
- `point_verifier/data/lending_proof_nonce1.json`

### 4. 运行 Foundry 全栈测试套件
```bash
cd point_verifier
forge test -vv
```

预期通过全部 3 个测试套件（5 个测试用例）：

| 测试用例 | 验证内容 |
| :--- | :--- |
| `PointTest::test_compare_with_rust` | EVM `0x07` (`ecMul`) 与 Rust G1 标量乘法输出完全一致 |
| `G2Test::test_final_verification_pipeline` | JSON 数据管线与 `Groth16Verifier` Yul 汇编调用联调 |
| `LendingPoolTest::test_FullZkLendingPipelineAndReplayProtection` | 真实 Groth16 借款（Nonce 0）→ 重放攻击拦截 → 更新 Nonce 1 二次借款 |
| `LendingPoolTest::test_TamperedBorrowAmountRejected` | 篡改借款金额（50 → 60）被链上 `ecPairing` 拦截 |
| `LendingPoolTest::test_StandardTierRiskControl` | 匿名标准通道 150% 抵押率风控与正常还款 |

### 5. 本地 Anvil 链上部署与实测
终端 1 启动本地节点：
```bash
anvil
```
终端 2 广播部署 `LendingGroth16Verifier` 与 `LendingPool` 并执行首笔 ZK 借款：
```bash
cd point_verifier
forge script script/DeployLending.s.sol:DeployLendingScript --rpc-url http://127.0.0.1:8545 --broadcast
```

---

## 安全说明
- `zk_lending_prover` 中使用了确定性随机种子（`StdRng::seed_from_u64`）与 `DeployLending.s.sol` 中的 Anvil 默认测试私钥，**仅用于教学与本地测试复现**，切勿直接用于生产环境或主网资产。

## License
MIT
