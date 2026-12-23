// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

contract Groth16Verifier {
    // 🏛️ 密码学有限域常量配置（BN254 曲线）
    uint256 constant P = 21888242871839275222246405745257275088696311157297823662689037894645226208583;
    uint256 constant Q = 21888242871839275222246405745257275088548364400416034343698204186575808495617;

    function verifyProof(
        uint256[2] calldata a_raw,
        uint256[2][2] calldata b_raw,
        uint256[2] calldata c_raw,
        uint256[] calldata input
    ) public view returns (bool) {
        
        // 1. 严格的边界安全检查
        for (uint256 i = 0; i < input.length; i++) {
            require(input[i] < Q, "Public input overflow scalar field!");
        }
        require(a_raw[0] < P && a_raw[1] < P, "Point A overflow base field!");
        require(c_raw[0] < P && c_raw[1] < P, "Point C overflow base field!");

        // 2. 动态分配一块连续的 768 字节内存（24个uint256槽位）
        bytes memory pairingInput = new bytes(768);

        // 3. 使用内存安全汇编进行一维化平铺装填
        assembly ("memory-safe") {
            let start := add(pairingInput, 0x20)

            // 🌟 核心破局点：在汇编内部，直接硬编码引入曲线常量 p
            // 彻底摆脱外部常量带来的 _slot 误判阴魂！
            let p := 21888242871839275222246405745257275088696311157297823662689037894645226208583

            // 第一对：e(A, B) -> 共 6 个 uint256
            mstore(start, calldataload(a_raw))
            mstore(add(start, 0x20), calldataload(add(a_raw, 0x20)))
            mstore(add(start, 0x40), calldataload(b_raw))
            mstore(add(start, 0x60), calldataload(add(b_raw, 0x20)))
            mstore(add(start, 0x80), calldataload(add(b_raw, 0x40)))
            mstore(add(start, 0xa0), calldataload(add(b_raw, 0x60)))

            // 第二对：e(-IC, vk_gamma) -> 2个G1, 4个G2
            // 优雅地使用 p 局部变量做取反运算
            mstore(add(start, 0xc0), 1)
            mstore(add(start, 0xe0), sub(p, 2)) // p - 2
            
            mstore(add(start, 0x100), 0x11)
            mstore(add(start, 0x120), 0x12)
            mstore(add(start, 0x140), 0x13)
            mstore(add(start, 0x160), 0x14)

            // 第三对：e(-C, vk_delta) -> 2个G1, 4个G2
            mstore(add(start, 0x180), calldataload(c_raw))
            mstore(add(start, 0x1a0), sub(p, calldataload(add(c_raw, 0x20)))) // p - C[1]
            
            mstore(add(start, 0x1c0), 0x21)
            mstore(add(start, 0x1e0), 0x22)
            mstore(add(start, 0x200), 0x23)
            mstore(add(start, 0x220), 0x24)

            // 第四对：e(-vk_alpha, vk_beta) -> 2个G1, 4个G2
            mstore(add(start, 0x240), 1)
            mstore(add(start, 0x260), sub(p, 2)) // p - 2
            
            mstore(add(start, 0x280), 0x31)
            mstore(add(start, 0x2a0), 0x32)
            mstore(add(start, 0x2c0), 0x33)
            mstore(add(start, 0x2e0), 0x34)
        }

        // 4. 轰炸 0x08 配对合约
        bytes memory pairingOutput = new bytes(32);
        uint256 success;

        assembly ("memory-safe") {
            success := staticcall(
                gas(),
                0x08,
                add(pairingInput, 0x20),
                768,
                add(pairingOutput, 0x20),
                32
            )
        }

        if (success == 0) return false;
        uint256 result = abi.decode(pairingOutput, (uint256));
        return result == 1;
    }
}