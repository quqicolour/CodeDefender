// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import "../interfaces/IAccessControlPlus.sol";

/**
 * @title AccessControlPlus
 * @dev 扩展的 RBAC 实现：
 *      - 基于 OpenZeppelin AccessControl 但使用自定义错误
 *      - 支持临时角色（Ephemeral Roles），过期自动作废
 *      - 权限分层：GOVERNOR / EMERGENCY / PARAM / SENTINEL
 *      - 原生适配多签（任何角色都可授予给 Gnosis Safe 地址）
 */
abstract contract AccessControlPlus is IAccessControlPlus {
    // ===== 角色常量 =====
    bytes32 public constant DEFAULT_ADMIN_ROLE = 0x00;
    bytes32 public constant GOVERNOR_ROLE = keccak256("GOVERNOR_ROLE");
    bytes32 public constant EMERGENCY_ROLE = keccak256("EMERGENCY_ROLE");
    bytes32 public constant PARAM_ROLE = keccak256("PARAM_ROLE");
    bytes32 public constant SENTINEL_ROLE = keccak256("SENTINEL_ROLE");

    // ===== 状态 =====
    mapping(bytes32 => mapping(address => bool)) private _roles;
    mapping(bytes32 => bytes32) private _roleAdmin;

    struct EphemeralRole {
        uint64 expiryBlock;
        bool exists;
    }
    mapping(bytes32 => mapping(address => EphemeralRole)) private _ephemeralRoles;

    // ===== 修饰符 =====
    modifier onlyRole(bytes32 role) {
        _checkRole(role, msg.sender);
        _;
    }

    // ===== 构造函数 / 初始化 =====
    constructor() {
        _roleAdmin[DEFAULT_ADMIN_ROLE] = DEFAULT_ADMIN_ROLE;
        _roleAdmin[GOVERNOR_ROLE] = DEFAULT_ADMIN_ROLE;
        _roleAdmin[EMERGENCY_ROLE] = GOVERNOR_ROLE;
        _roleAdmin[PARAM_ROLE] = GOVERNOR_ROLE;
        _roleAdmin[SENTINEL_ROLE] = GOVERNOR_ROLE;
    }

    // ===== 内部函数 =====

    function _checkRole(bytes32 role, address account) internal view {
        if (!hasRole(role, account)) {
            revert AccessControlPlus__Unauthorized(role, account);
        }
    }

    function _grantRole(bytes32 role, address account) internal {
        if (_roles[role][account]) revert AccessControlPlus__RoleAlreadyGranted();
        _roles[role][account] = true;
        emit RoleGranted(role, account, msg.sender);
    }

    function _revokeRole(bytes32 role, address account) internal {
        _roles[role][account] = false;
        emit RoleRevoked(role, account, msg.sender);
    }

    // ===== 外部函数 =====

    function hasRole(bytes32 role, address account) public view override returns (bool) {
        // 先检查永久角色
        if (_roles[role][account]) return true;
        // 再检查临时角色（含过期校验）
        EphemeralRole memory ephemeral = _ephemeralRoles[role][account];
        if (ephemeral.exists && block.number <= ephemeral.expiryBlock) {
            return true;
        }
        return false;
    }

    function getRoleAdmin(bytes32 role) public view override returns (bytes32) {
        return _roleAdmin[role];
    }

    function grantRole(bytes32 role, address account) external override onlyRole(getRoleAdmin(role)) {
        _grantRole(role, account);
    }

    function revokeRole(bytes32 role, address account) external override onlyRole(getRoleAdmin(role)) {
        _revokeRole(role, account);
        // 同时清理临时角色
        if (_ephemeralRoles[role][account].exists) {
            delete _ephemeralRoles[role][account];
        }
    }

    function renounceRole(bytes32 role) external override {
        _revokeRole(role, msg.sender);
        if (_ephemeralRoles[role][msg.sender].exists) {
            delete _ephemeralRoles[role][msg.sender];
        }
    }

    function grantEphemeralRole(bytes32 role, address account, uint64 expiryBlock) external override onlyRole(getRoleAdmin(role)) {
        if (expiryBlock <= block.number) {
            revert AccessControlPlus__InvalidExpiryBlock(expiryBlock);
        }
        _ephemeralRoles[role][account] = EphemeralRole({expiryBlock: expiryBlock, exists: true});
        emit EphemeralRoleGranted(role, account, expiryBlock);
    }

    function revokeEphemeralRole(bytes32 role, address account, string calldata reason) external override onlyRole(getRoleAdmin(role)) {
        delete _ephemeralRoles[role][account];
        emit EphemeralRoleRevoked(role, account, reason);
    }

    function isEphemeralRoleValid(bytes32 role, address account) external view override returns (bool) {
        EphemeralRole memory ephemeral = _ephemeralRoles[role][account];
        return ephemeral.exists && block.number <= ephemeral.expiryBlock;
    }

    function setRoleAdmin(bytes32 role, bytes32 adminRole) external override onlyRole(DEFAULT_ADMIN_ROLE) {
        // 防止移除 DEFAULT_ADMIN_ROLE 的管理能力
        if (role == DEFAULT_ADMIN_ROLE && adminRole != DEFAULT_ADMIN_ROLE) {
            revert AccessControlPlus__CannotRevokeOwnAdmin();
        }
        bytes32 previousAdminRole = _roleAdmin[role];
        _roleAdmin[role] = adminRole;
        emit RoleAdminChanged(role, previousAdminRole, adminRole);
    }
}
