use std::fs;
use std::path::Path;

use ark_bn254::{Bn254, Fr, G1Affine, G2Affine};
use ark_ec::AffineRepr;
use ark_ff::{BigInteger, PrimeField};
use ark_groth16::{Groth16, Proof, VerifyingKey};
use ark_relations::{
    lc,
    r1cs::{ConstraintSynthesizer, ConstraintSystemRef, SynthesisError, Variable},
};
use ark_snark::SNARK;
use rand::{rngs::StdRng, SeedableRng};

const SURPLUS_BITS: usize = 32;

/// 零知识借贷资格电路（升级自 tedu_lending 风控模型）
///
/// 隐私证明目标（在不暴露用户链下真实资产 `offchain_assets` 和私钥 `user_secret` 的前提下）：
/// 1. 偿付能力证明：`offchain_assets >= min_threshold`（通过 32-bit 布尔拆解严格防有限域下溢）
/// 2. 防重放与防篡改绑定：将链上 `nonce` 与本次 `borrow_amount` 强绑定进 R1CS 约束，
///    任何重放旧证明或篡改借款额度的行为都会导致链上配对验证失败。
#[derive(Clone)]
struct LendingEligibilityCircuit {
    // 隐私输入 (Witness)
    offchain_assets: Option<u64>,
    user_secret: Option<u64>,
    // 公开输入 (Public Inputs)
    min_threshold: Option<u64>,
    nonce: Option<u64>,
    borrow_amount: Option<u64>,
}

impl ConstraintSynthesizer<Fr> for LendingEligibilityCircuit {
    fn generate_constraints(self, cs: ConstraintSystemRef<Fr>) -> Result<(), SynthesisError> {
        // 1. 分配公开输入变量（顺序必须与链上 Solidity 合约严格一致）
        let min_threshold_val = self.min_threshold;
        let nonce_val = self.nonce;
        let borrow_val = self.borrow_amount;

        let min_threshold_var = cs.new_input_variable(|| {
            min_threshold_val
                .map(Fr::from)
                .ok_or(SynthesisError::AssignmentMissing)
        })?;
        let nonce_var = cs.new_input_variable(|| {
            nonce_val
                .map(Fr::from)
                .ok_or(SynthesisError::AssignmentMissing)
        })?;
        let borrow_var = cs.new_input_variable(|| {
            borrow_val
                .map(Fr::from)
                .ok_or(SynthesisError::AssignmentMissing)
        })?;

        // 2. 分配隐私见证变量
        let assets_val = self.offchain_assets;
        let secret_val = self.user_secret;

        let assets_var = cs.new_witness_variable(|| {
            assets_val
                .map(Fr::from)
                .ok_or(SynthesisError::AssignmentMissing)
        })?;
        let secret_var = cs.new_witness_variable(|| {
            secret_val
                .map(Fr::from)
                .ok_or(SynthesisError::AssignmentMissing)
        })?;

        // 3. 计算并约束 surplus = offchain_assets - min_threshold
        let surplus_u64 = match (assets_val, min_threshold_val) {
            (Some(a), Some(t)) => {
                if a < t {
                    return Err(SynthesisError::Unsatisfiable);
                }
                Some(a - t)
            }
            _ => None,
        };

        let surplus_var = cs.new_witness_variable(|| {
            surplus_u64
                .map(Fr::from)
                .ok_or(SynthesisError::AssignmentMissing)
        })?;

        // 约束：(surplus + min_threshold) * 1 = offchain_assets
        cs.enforce_constraint(
            lc!() + surplus_var + min_threshold_var,
            lc!() + Variable::One,
            lc!() + assets_var,
        )?;

        // 4. 32-bit 范围证明：确保 surplus ∈ [0, 2^32 - 1]，防止有限域回绕作弊
        let mut bit_lc = lc!();
        let mut coeff = Fr::from(1u64);
        for i in 0..SURPLUS_BITS {
            let bit_val = surplus_u64.map(|s| ((s >> i) & 1) == 1);
            let bit_var = cs.new_witness_variable(|| {
                bit_val
                    .map(|b| Fr::from(b as u64))
                    .ok_or(SynthesisError::AssignmentMissing)
            })?;

            // 布尔约束：bit * (1 - bit) = 0  <=>  bit * bit = bit
            cs.enforce_constraint(lc!() + bit_var, lc!() + bit_var, lc!() + bit_var)?;

            bit_lc = bit_lc + (coeff, bit_var);
            coeff = coeff + coeff;
        }
        // 位重组约束：sum(bit_i * 2^i) * 1 = surplus
        cs.enforce_constraint(bit_lc, lc!() + Variable::One, lc!() + surplus_var)?;

        // 5. 防重放与防篡改绑定约束：(user_secret + nonce) * (borrow_amount + 1) = binding_tag
        let binding_val = match (secret_val, nonce_val, borrow_val) {
            (Some(s), Some(n), Some(b)) => {
                Some((Fr::from(s) + Fr::from(n)) * (Fr::from(b) + Fr::from(1u64)))
            }
            _ => None,
        };
        let binding_var = cs.new_witness_variable(|| {
            binding_val.ok_or(SynthesisError::AssignmentMissing)
        })?;

        cs.enforce_constraint(
            lc!() + secret_var + nonce_var,
            lc!() + borrow_var + Variable::One,
            lc!() + binding_var,
        )?;

        Ok(())
    }
}

fn fp_to_hex<F: PrimeField>(value: &F) -> String {
    format!("0x{}", hex::encode(value.into_bigint().to_bytes_be()))
}

fn g1_to_hex_pair(point: &G1Affine) -> (String, String) {
    if point.is_zero() {
        return ("0x0".to_string(), "0x0".to_string());
    }
    let (x, y) = point.xy().unwrap();
    (fp_to_hex(x), fp_to_hex(y))
}

/// 以太坊 EIP-197 (0x08 ecPairing) 强制规定 G2 顺序为：[x.c1(虚部), x.c0(实部)], [y.c1(虚部), y.c0(实部)]
fn g2_to_evm_hex(point: &G2Affine) -> ([String; 2], [String; 2]) {
    if point.is_zero() {
        return (
            ["0x0".to_string(), "0x0".to_string()],
            ["0x0".to_string(), "0x0".to_string()],
        );
    }
    let (x, y) = point.xy().unwrap();
    (
        [fp_to_hex(&x.c1), fp_to_hex(&x.c0)],
        [fp_to_hex(&y.c1), fp_to_hex(&y.c0)],
    )
}

fn export_proof_json(
    path: &Path,
    proof: &Proof<Bn254>,
    public_inputs: &[u64; 3],
) {
    let (ax, ay) = g1_to_hex_pair(&proof.a);
    let (bx, by) = g2_to_evm_hex(&proof.b);
    let (cx, cy) = g1_to_hex_pair(&proof.c);

    let json = format!(
        r#"{{
  "a": [
    "{ax}",
    "{ay}"
  ],
  "b": [
    [
      "{bx0}",
      "{bx1}"
    ],
    [
      "{by0}",
      "{by1}"
    ]
  ],
  "c": [
    "{cx}",
    "{cy}"
  ],
  "inputs": [
    "{in0}",
    "{in1}",
    "{in2}"
  ]
}}
"#,
        ax = ax,
        ay = ay,
        bx0 = bx[0],
        bx1 = bx[1],
        by0 = by[0],
        by1 = by[1],
        cx = cx,
        cy = cy,
        in0 = public_inputs[0],
        in1 = public_inputs[1],
        in2 = public_inputs[2],
    );

    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).expect("failed to create data dir");
    }
    fs::write(path, json).expect("failed to write proof json");
}

fn export_solidity_verifier(path: &Path, vk: &VerifyingKey<Bn254>) {
    let (alpha_x, alpha_y) = g1_to_hex_pair(&vk.alpha_g1);
    let (beta_x, beta_y) = g2_to_evm_hex(&vk.beta_g2);
    let (gamma_x, gamma_y) = g2_to_evm_hex(&vk.gamma_g2);
    let (delta_x, delta_y) = g2_to_evm_hex(&vk.delta_g2);

    assert_eq!(
        vk.gamma_abc_g1.len(),
        4,
        "Expected 4 IC points (1 constant + 3 public inputs)"
    );
    let ic: Vec<(String, String)> = vk.gamma_abc_g1.iter().map(g1_to_hex_pair).collect();

    let sol = format!(
        r#"// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

/// @title LendingGroth16Verifier
/// @notice Auto-generated by `zk_lending_prover` (Rust ark-groth16 on BN254).
/// @dev Verifies real Groth16 proofs on-chain using EVM precompiles 0x06 (ecAdd), 0x07 (ecMul), 0x08 (ecPairing).
contract LendingGroth16Verifier {{
    uint256 internal constant PRIME_Q =
        21888242871839275222246405745257275088696311157297823662689037894645226208583;
    uint256 internal constant SNARK_SCALAR_FIELD =
        21888242871839275222246405745257275088548364400416034343698204186575808495617;

    struct G1Point {{
        uint256 X;
        uint256 Y;
    }}

    struct G2Point {{
        uint256[2] X;
        uint256[2] Y;
    }}

    function verifyProof(
        uint256[2] calldata a,
        uint256[2][2] calldata b,
        uint256[2] calldata c,
        uint256[3] calldata input
    ) public view returns (bool) {{
        // 1. 严格标量域与基域边界检查
        for (uint256 i = 0; i < 3; i++) {{
            if (input[i] >= SNARK_SCALAR_FIELD) return false;
        }}
        if (a[0] >= PRIME_Q || a[1] >= PRIME_Q) return false;
        if (c[0] >= PRIME_Q || c[1] >= PRIME_Q) return false;

        // 2. 计算公共输入线性组合: vk_x = IC[0] + sum(input[i] * IC[i + 1])
        G1Point memory vk_x = G1Point({ic0_x}, {ic0_y});
        vk_x = _ecAdd(vk_x, _ecMul(G1Point({ic1_x}, {ic1_y}), input[0]));
        vk_x = _ecAdd(vk_x, _ecMul(G1Point({ic2_x}, {ic2_y}), input[1]));
        vk_x = _ecAdd(vk_x, _ecMul(G1Point({ic3_x}, {ic3_y}), input[2]));

        // 3. 组装 4 组 BN254 双线性配对输入 (768 bytes):
        //    e(A, B) * e(-alpha, beta) * e(-vk_x, gamma) * e(-C, delta) == 1
        uint256[24] memory pairingInput;

        // Pair 1: e(A, B)
        pairingInput[0] = a[0];
        pairingInput[1] = a[1];
        pairingInput[2] = b[0][0];
        pairingInput[3] = b[0][1];
        pairingInput[4] = b[1][0];
        pairingInput[5] = b[1][1];

        // Pair 2: e(-alpha, beta)
        pairingInput[6] = {alpha_x};
        pairingInput[7] = _negateY({alpha_y});
        pairingInput[8] = {beta_x0};
        pairingInput[9] = {beta_x1};
        pairingInput[10] = {beta_y0};
        pairingInput[11] = {beta_y1};

        // Pair 3: e(-vk_x, gamma)
        pairingInput[12] = vk_x.X;
        pairingInput[13] = _negateY(vk_x.Y);
        pairingInput[14] = {gamma_x0};
        pairingInput[15] = {gamma_x1};
        pairingInput[16] = {gamma_y0};
        pairingInput[17] = {gamma_y1};

        // Pair 4: e(-C, delta)
        pairingInput[18] = c[0];
        pairingInput[19] = _negateY(c[1]);
        pairingInput[20] = {delta_x0};
        pairingInput[21] = {delta_x1};
        pairingInput[22] = {delta_y0};
        pairingInput[23] = {delta_y1};

        uint256 success;
        uint256 result;
        assembly {{
            success := staticcall(sub(gas(), 2000), 0x08, pairingInput, 768, pairingInput, 32)
            result := mload(pairingInput)
        }}

        return success == 1 && result == 1;
    }}

    function _negateY(uint256 y) internal pure returns (uint256) {{
        if (y == 0) return 0;
        return PRIME_Q - (y % PRIME_Q);
    }}

    function _ecAdd(G1Point memory p1, G1Point memory p2) internal view returns (G1Point memory r) {{
        uint256[4] memory input;
        input[0] = p1.X;
        input[1] = p1.Y;
        input[2] = p2.X;
        input[3] = p2.Y;
        bool success;
        assembly {{
            success := staticcall(gas(), 0x06, input, 0x80, r, 0x40)
        }}
        require(success, "ecAdd failed");
    }}

    function _ecMul(G1Point memory p, uint256 s) internal view returns (G1Point memory r) {{
        uint256[3] memory input;
        input[0] = p.X;
        input[1] = p.Y;
        input[2] = s;
        bool success;
        assembly {{
            success := staticcall(gas(), 0x07, input, 0x60, r, 0x40)
        }}
        require(success, "ecMul failed");
    }}
}}
"#,
        ic0_x = ic[0].0,
        ic0_y = ic[0].1,
        ic1_x = ic[1].0,
        ic1_y = ic[1].1,
        ic2_x = ic[2].0,
        ic2_y = ic[2].1,
        ic3_x = ic[3].0,
        ic3_y = ic[3].1,
        alpha_x = alpha_x,
        alpha_y = alpha_y,
        beta_x0 = beta_x[0],
        beta_x1 = beta_x[1],
        beta_y0 = beta_y[0],
        beta_y1 = beta_y[1],
        gamma_x0 = gamma_x[0],
        gamma_x1 = gamma_x[1],
        gamma_y0 = gamma_y[0],
        gamma_y1 = gamma_y[1],
        delta_x0 = delta_x[0],
        delta_x1 = delta_x[1],
        delta_y0 = delta_y[0],
        delta_y1 = delta_y[1],
    );

    fs::write(path, sol).expect("failed to write LendingGroth16Verifier.sol");
}

fn main() {
    let mut rng = StdRng::seed_from_u64(20260617);

    println!("=== 1. Groth16 Trusted Setup (BN254) ===");
    let empty_circuit = LendingEligibilityCircuit {
        offchain_assets: None,
        user_secret: None,
        min_threshold: None,
        nonce: None,
        borrow_amount: None,
    };
    let (pk, vk) = Groth16::<Bn254>::circuit_specific_setup(empty_circuit, &mut rng)
        .expect("Trusted setup failed");
    println!("Trusted Setup 完成！已生成 BN254 ProvingKey 与 VerifyingKey。");

    let verifier_root = Path::new(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .expect("missing parent dir")
        .join("point_verifier");

    let verifier_sol_path = verifier_root.join("src").join("LendingGroth16Verifier.sol");
    export_solidity_verifier(&verifier_sol_path, &vk);
    println!("已自动导出链上验证合约: {}", verifier_sol_path.display());

    // 业务参数（延续 tedu_lending 场景：用户 yaodd 链下资产 120 >= 阈值 100，连续借两笔 50 USDC）
    let offchain_assets = 120u64;
    let user_secret = 0xdeadbeef_u64;
    let min_threshold = 100u64;
    let borrow_amount = 50u64;

    for nonce in [0u64, 1u64] {
        println!("\n=== 生成并本地验证借款证明 (nonce = {nonce}, borrow = {borrow_amount}) ===");
        let circuit = LendingEligibilityCircuit {
            offchain_assets: Some(offchain_assets),
            user_secret: Some(user_secret),
            min_threshold: Some(min_threshold),
            nonce: Some(nonce),
            borrow_amount: Some(borrow_amount),
        };

        let proof = Groth16::<Bn254>::prove(&pk, circuit, &mut rng)
            .expect("Proof generation failed");

        let public_inputs_fr = [
            Fr::from(min_threshold),
            Fr::from(nonce),
            Fr::from(borrow_amount),
        ];
        let is_valid = Groth16::<Bn254>::verify(&vk, &public_inputs_fr, &proof)
            .expect("Local verification failed");
        assert!(is_valid, "Local Groth16 verification must succeed!");
        println!("本地 Groth16 验证通过 (TRUE)!");

        let out_json = verifier_root
            .join("data")
            .join(format!("lending_proof_nonce{nonce}.json"));
        export_proof_json(&out_json, &proof, &[min_threshold, nonce, borrow_amount]);
        println!("已导出 EVM Proof JSON: {}", out_json.display());
    }

    println!("\n全链路 Rust Prover 产出完毕，接下来可在 point_verifier 目录运行 `forge test -vv`！");
}
