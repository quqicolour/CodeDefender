// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

/**
 * @title IAccessControlPlus
 * @dev 扩展的基于角色的访问控制接口，支持临时授权、分层权限和多签集成。
 */
interface IAccessControlPlus {
    // ===== 角色定义 =====
    // bytes32 public constant GOVERNOR_ROLE = keccak256("GOVERNOR_ROLE");
    // bytes32 public constant EMERGENCY_ROLE = keccak256("EMERGENCY_ROLE");
    // bytes32 public constant PARAM_ROLE = keccak256("PARAM_ROLE");
    // bytes32 public constant SENTINEL_ROLE = keccak256("SENTINEL_ROLE");

    // ===== 事件 =====
    event RoleGranted(bytes32 indexed role, address indexed account, address indexed sender);
    event RoleRevoked(bytes32 indexed role, address indexed account, address indexed sender);
    event EphemeralRoleGranted(bytes32 indexed role, address indexed account, uint64 expiryBlock);
    event EphemeralRoleRevoked(bytes32 indexed role, address indexed account, string reason);
    event RoleAdminChanged(bytes32 indexed role, bytes32 indexed previousAdminRole, bytes32 indexed newAdminRole);

    // ===== 错误 =====
    error AccessControlPlus__Unauthorized(bytes32 role, address account);
    error AccessControlPlus__EphemeralRoleExpired(bytes32 role, address account);
    error AccessControlPlus__InvalidExpiryBlock(uint64 expiryBlock);
    error AccessControlPlus__CannotRevokeOwnAdmin();
    error AccessControlPlus__RoleAlreadyGranted();

    // ===== 核心函数 =====

    /**
     * @dev 检查账户是否拥有指定角色（包括临时角色，但会验证是否过期）。
     */
    function hasRole(bytes32 role, address account) external view returns (bool);

    /**
     * @dev 获取角色的管理员角色。
     */
    function getRoleAdmin(bytes32 role) external view returns (bytes32);

    /**
     * @dev 授予永久角色。只能由角色管理员调用。
     */
    function grantRole(bytes32 role, address account) external;

    /**
     * @dev 撤销角色。只能由角色管理员调用。
     */
    function revokeRole(bytes32 role, address account) external;

    /**
     * @dev 自己放弃角色。
     */
    function renounceRole(bytes32 role) external;

    /**
     * @dev 授予临时角色，在指定块高后自动失效。
     * @param role 角色标识
     * @param account 目标账户
     * @param expiryBlock 过期块高（必须大于当前块高）
     */
    function grantEphemeralRole(bytes32 role, address account, uint64 expiryBlock) external;

    /**
     * @dev 提前撤销临时角色。
     */
    function revokeEphemeralRole(bytes32 role, address account, string calldata reason) external;

    /**
     * @dev 检查账户的临时角色是否有效。
     */
    function isEphemeralRoleValid(bytes32 role, address account) external view returns (bool);

    /**
     * @dev 设置角色的管理员角色。只能由 DEFAULT_ADMIN_ROLE 调用。
     */
    function setRoleAdmin(bytes32 role, bytes32 adminRole) external;
}
