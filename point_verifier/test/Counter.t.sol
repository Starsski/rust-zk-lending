// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "forge-std/Test.sol";

contract PointTest is Test {
    function test_compare_with_rust() public view {
        // 1. 准备输入数据：始祖生成元 (1, 2) 乘以 3
        uint256 x = 1;
        uint256 y = 2;
        uint256 k = 3;

        // 2. 打包数据为 96 字节 [X][Y][k]
        bytes memory input = abi.encodePacked(x, y, k);
        // 3. 准备 64 字节接收返回值
        bytes memory output = new bytes(64);

        // 4. 用 uint256 承接状态，消除类型转换隐患
        uint256 success;

        // 5. 见证奇迹的汇编块
        assembly {
            success := staticcall(
                gas(),
                0x07,           // 🌟 核心修复：直接在汇编内写死纯数字地址常量 0x07，彻底根除 Error(7615)
                add(input, 0x20),
                96,
                add(output, 0x20),
                64
            )
        }

        // 6. 断言底层调用是否成功
        require(success == 1, "ecMul call failed");

        // 7. 解码返回的 64 字节数据，得到 EVM 计算出来的坐标
        (uint256 evm_new_x, uint256 evm_new_y) = abi.decode(output, (uint256, uint256));

        // 8. 终极比对：硬编码你在 Rust 终端打印的真实大端序 Hex 
        assertEq(evm_new_x, 0x0769bf9ac56bea3ff40232bcb1b6bd159315d84715b8e679f2d355961915abf0);
        assertEq(evm_new_y, 0x2ab799bee0489429554fdb7c8d086475319e63b40b9c5b57cdf1ff3dd9fe2261);
        
        console.log("---------------------------------------------------------");
        console.log("Success! EVM point multiplication matches Rust perfectly!");
        console.log("---------------------------------------------------------");
    }
    }