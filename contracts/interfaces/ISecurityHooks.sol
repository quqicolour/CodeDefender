// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

/**
 * @title ISecurityHooks
 * @dev 安全钩子系统接口，借鉴 Uniswap v4 Hooks 思想。
 *      在核心操作前后执行安全检查。
 */
interface ISecurityHooks {
    // ===== 事件 =====
    event BeforeOpChecked(address indexed caller, bytes4 indexed selector, bool passed);
    event AfterOpChecked(address indexed caller, bytes4 indexed selector, bool passed);
    event HookRegistered(bytes4 indexed selector, address indexed hook);
    event BlacklistUpdated(address indexed account, bool blacklisted);

    // ===== 错误 =====
    error SecurityHooks__Blacklisted(address account);
    error SecurityHooks__BeforeOpFailed(bytes4 selector, string reason);
    error SecurityHooks__AfterOpFailed(bytes4 selector, string reason);
    error SecurityHooks__SlippageExceeded(uint256 expected, uint256 actual);
    error SecurityHooks__PoolBalanceAbnormal(uint256 expectedMin, uint256 actual);

    // ===== 核心函数 =====

    /**
     * @dev 操作前钩子。modifier 应首先调用此函数。
     * @param caller 调用者
     * @param selector 当前函数选择器
     * @param data 附加数据
     */
    function beforeOp(address caller, bytes4 selector, bytes calldata data) external;

    /**
     * @dev 操作后钩子。modifier 应在函数体后调用此函数。
     * @param caller 调用者
     * @param selector 当前函数选择器
     * @param data 附加数据
     */
    function afterOp(address caller, bytes4 selector, bytes calldata data) external;

    /**
     * @dev 注册某个函数选择器的钩子合约。
     */
    function registerHook(bytes4 selector, address hook) external;

    /**
     * @dev 设置黑名单状态。
     */
    function setBlacklist(address account, bool blacklisted) external;

    /**
     * @dev 检查地址是否在黑名单中。
     */
    function isBlacklisted(address account) external view returns (bool);
}

/**
 * @title IHook
 * @dev 单个钩子合约接口，可由第三方协议实现。
 */
interface IHook {
    function beforeOperation(address caller, bytes4 selector, bytes calldata data) external;
    function afterOperation(address caller, bytes4 selector, bytes calldata data) external;
}
