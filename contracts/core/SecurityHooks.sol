// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import "../interfaces/ISecurityHooks.sol";
import "./AccessControlPlus.sol";

/**
 * @title SecurityHooks
 * @dev 安全钩子系统实现：
 *      - 支持黑名单检查
 *      - 支持函数级别的 beforeOp / afterOp 钩子
 *      - 可注册外部 IHook 合约
 *      - 滑点和池子余额异常检查（需子类提供具体数值）
 */
abstract contract SecurityHooks is ISecurityHooks, AccessControlPlus {
    // ===== 状态 =====
    mapping(address => bool) private _blacklist;
    mapping(bytes4 => address) private _hooks; // selector => hook contract

    // ===== 修饰符 =====
    modifier secureOp(bytes4 selector, bytes calldata data) {
        beforeOp(msg.sender, selector, data);
        _;
        afterOp(msg.sender, selector, data);
    }

    // ===== 外部函数 =====

    function beforeOp(address caller, bytes4 selector, bytes calldata data) public override {
        if (_blacklist[caller]) {
            revert SecurityHooks__Blacklisted(caller);
        }

        // 调用外部钩子（如果已注册）
        address hook = _hooks[selector];
        if (hook != address(0)) {
            IHook(hook).beforeOperation(caller, selector, data);
        }

        // 子类可扩展
        _beforeOpHook(caller, selector, data);

        emit BeforeOpChecked(caller, selector, true);
    }

    function afterOp(address caller, bytes4 selector, bytes calldata data) public override {
        // 调用外部钩子（如果已注册）
        address hook = _hooks[selector];
        if (hook != address(0)) {
            IHook(hook).afterOperation(caller, selector, data);
        }

        // 子类可扩展
        _afterOpHook(caller, selector, data);

        emit AfterOpChecked(caller, selector, true);
    }

    function registerHook(bytes4 selector, address hook) external override onlyRole(GOVERNOR_ROLE) {
        _hooks[selector] = hook;
        emit HookRegistered(selector, hook);
    }

    function setBlacklist(address account, bool blacklisted) external override onlyRole(SENTINEL_ROLE) {
        _blacklist[account] = blacklisted;
        emit BlacklistUpdated(account, blacklisted);
    }

    function isBlacklisted(address account) external view override returns (bool) {
        return _blacklist[account];
    }

    // ===== 内部可重写函数 =====

    function _beforeOpHook(address caller, bytes4 selector, bytes calldata data) internal virtual {
        (caller, selector, data); // 消除 unused 警告，供子类扩展
    }

    function _afterOpHook(address caller, bytes4 selector, bytes calldata data) internal virtual {
        (caller, selector, data);
    }
}
