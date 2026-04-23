// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import "../interfaces/ITimelock.sol";
import "./SecurityHooks.sol";

/**
 * @title Timelock
 * @dev 透明化时间锁实现。
 *      继承链位置：SecurityHooks -> Timelock -> CircuitBreaker -> WithdrawalQueue -> SecureProtocol
 */
abstract contract Timelock is ITimelock, SecurityHooks {
    // ===== 常量 =====
    uint256 public constant override MINIMUM_DELAY = 12 hours;
    uint256 public constant override MAXIMUM_DELAY = 30 days;
    uint256 public constant override GRACE_PERIOD = 14 days;

    // ===== 状态 =====
    uint256 public delay;
    mapping(bytes32 => TimelockedOperation) private _operations;
    bytes32[] private _pendingIds;
    mapping(bytes32 => uint256) private _pendingIndex; // id => index+1 (0 表示不存在)

    // ===== 修饰符 =====
    modifier onlyGovernorOrSelf() {
        if (msg.sender != address(this) && !hasRole(GOVERNOR_ROLE, msg.sender)) {
            revert AccessControlPlus__Unauthorized(GOVERNOR_ROLE, msg.sender);
        }
        _;
    }

    // ===== 构造函数 / 初始化 =====
    constructor() {}

    function _initTimelock(uint256 initialDelay) internal {
        if (initialDelay < MINIMUM_DELAY) revert Timelock__DelayTooShort(initialDelay, MINIMUM_DELAY);
        if (initialDelay > MAXIMUM_DELAY) revert Timelock__DelayTooLong(initialDelay, MAXIMUM_DELAY);
        delay = initialDelay;
    }

    // ===== 外部函数 =====

    function propose(
        address target,
        bytes calldata data,
        string calldata description
    ) external override onlyGovernorOrSelf returns (bytes32 id) {
        id = keccak256(abi.encode(target, data, block.timestamp));
        uint256 eta = block.timestamp + delay;

        if (_operations[id].proposedAt != 0) {
            revert Timelock__AlreadyExecuted(id);
        }

        _operations[id] = TimelockedOperation({
            id: id,
            target: target,
            data: data,
            eta: eta,
            proposedAt: block.timestamp,
            executed: false,
            cancelled: false,
            description: description
        });

        _pendingIndex[id] = _pendingIds.length + 1;
        _pendingIds.push(id);

        emit OperationProposed(id, target, data, eta, description);
    }

    function execute(bytes32 id) external override returns (bool success) {
        TimelockedOperation storage op = _operations[id];
        if (op.proposedAt == 0) revert Timelock__OperationNotFound(id);
        if (op.executed) revert Timelock__AlreadyExecuted(id);
        if (op.cancelled) revert Timelock__AlreadyCancelled(id);
        if (block.timestamp < op.eta) revert Timelock__EtaNotReached(id, op.eta, block.timestamp);
        if (block.timestamp > op.eta + GRACE_PERIOD) revert Timelock__OperationNotFound(id);

        op.executed = true;
        _removePending(id);

        (success, ) = op.target.call(op.data);
        if (!success) revert Timelock__ExecutionFailed(id);

        emit OperationExecuted(id);
    }

    function cancel(bytes32 id, string calldata reason) external override onlyRole(GOVERNOR_ROLE) {
        TimelockedOperation storage op = _operations[id];
        if (op.proposedAt == 0) revert Timelock__OperationNotFound(id);
        if (op.executed) revert Timelock__AlreadyExecuted(id);
        if (op.cancelled) revert Timelock__AlreadyCancelled(id);

        op.cancelled = true;
        _removePending(id);

        emit OperationCancelled(id, msg.sender, reason);
    }

    function setDelay(uint256 newDelay) external override onlyGovernorOrSelf {
        if (newDelay < MINIMUM_DELAY) revert Timelock__DelayTooShort(newDelay, MINIMUM_DELAY);
        if (newDelay > MAXIMUM_DELAY) revert Timelock__DelayTooLong(newDelay, MAXIMUM_DELAY);
        uint256 oldDelay = delay;
        delay = newDelay;
        emit DelayChanged(oldDelay, newDelay);
    }

    function getOperation(bytes32 id) external view override returns (TimelockedOperation memory) {
        return _operations[id];
    }

    function isReady(bytes32 id) external view override returns (bool) {
        TimelockedOperation memory op = _operations[id];
        if (op.proposedAt == 0 || op.executed || op.cancelled) return false;
        return block.timestamp >= op.eta && block.timestamp <= op.eta + GRACE_PERIOD;
    }

    function isExpired(bytes32 id) external view override returns (bool) {
        TimelockedOperation memory op = _operations[id];
        if (op.proposedAt == 0 || op.executed || op.cancelled) return false;
        return block.timestamp > op.eta + GRACE_PERIOD;
    }

    function pendingOperations() external view override returns (bytes32[] memory) {
        return _pendingIds;
    }

    // ===== 内部函数 =====

    function _removePending(bytes32 id) internal {
        uint256 indexPlusOne = _pendingIndex[id];
        if (indexPlusOne == 0) return;

        uint256 index = indexPlusOne - 1;
        uint256 lastIndex = _pendingIds.length - 1;

        if (index != lastIndex) {
            bytes32 lastId = _pendingIds[lastIndex];
            _pendingIds[index] = lastId;
            _pendingIndex[lastId] = index + 1;
        }

        _pendingIds.pop();
        delete _pendingIndex[id];
    }
}
