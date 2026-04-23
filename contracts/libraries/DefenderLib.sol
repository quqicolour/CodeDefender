// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

/**
 * @title DefenderLib
 * @dev CodeDefender 工具库集合。
 */
library DefenderLib {
    // ===== 数学/安全计算 =====

    /**
     * @dev 安全加法，溢出回滚。
     */
    function safeAdd(uint256 a, uint256 b) internal pure returns (uint256) {
        unchecked {
            uint256 c = a + b;
            require(c >= a, "DefenderLib: add overflow");
            return c;
        }
    }

    /**
     * @dev 安全减法，下溢回滚。
     */
    function safeSub(uint256 a, uint256 b) internal pure returns (uint256) {
        unchecked {
            require(b <= a, "DefenderLib: sub underflow");
            return a - b;
        }
    }

    /**
     * @dev 计算变化率百分比：|new - old| * 1e18 / old
     */
    function deviationRate(uint256 oldValue, uint256 newValue) internal pure returns (uint256) {
        if (oldValue == 0) return newValue == 0 ? 0 : type(uint256).max;
        uint256 diff = newValue > oldValue ? newValue - oldValue : oldValue - newValue;
        return (diff * 1e18) / oldValue;
    }

    /**
     * @dev 检查值是否在预期范围内（含边界）。
     * @param value 当前值
     * @param expected 预期值
     * @param toleranceBps 容差（基点，如 100 = 1%）
     */
    function withinTolerance(
        uint256 value,
        uint256 expected,
        uint256 toleranceBps
    ) internal pure returns (bool) {
        if (expected == 0) return value == 0;
        uint256 diff = value > expected ? value - expected : expected - value;
        return (diff * 10000) <= expected * toleranceBps;
    }

    // ===== 地址/调用工具 =====

    /**
     * @dev 安全地发送 ETH，带 gas 限制防止重入。
     */
    function safeSendETH(address payable recipient, uint256 amount) internal returns (bool) {
        (bool success, ) = recipient.call{value: amount, gas: 30000}("");
        return success;
    }

    // ===== 时间/块高工具 =====

    /**
     * @dev 计算从某个时间点经过的块数估算（按 12 秒/块）。
     */
    function elapsedBlocks(uint256 sinceTimestamp) internal view returns (uint256) {
        if (block.timestamp <= sinceTimestamp) return 0;
        return (block.timestamp - sinceTimestamp) / 12;
    }

    /**
     * @dev 检查当前是否在时间窗口内。
     */
    function withinWindow(uint256 start, uint256 duration) internal view returns (bool) {
        return block.timestamp >= start && block.timestamp <= start + duration;
    }

    // ===== 哈希/ID 生成 =====

    /**
     * @dev 生成操作唯一 ID（用于时间锁、提现队列等）。
     */
    function operationId(
        address target,
        bytes memory data,
        uint256 nonce
    ) internal pure returns (bytes32) {
        return keccak256(abi.encode(target, data, nonce));
    }
}
