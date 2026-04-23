// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import "../interfaces/IWithdrawalQueue.sol";
import "./CircuitBreaker.sol";

/**
 * @title WithdrawalQueue
 * @dev 两阶段异步提现核心实现：
 *      - Request: 用户发起提现，资金锁定
 *      - Challenge Period: 观察期（可配置），Sentinel 可标记/取消异常请求
 *      - Claim: 观察期后用户领取资金
 *      - 每日限额：超过阈值自动触发长延时
 *      - 模拟接口：预执行检查是否会触发延时
 */
abstract contract WithdrawalQueue is IWithdrawalQueue, CircuitBreaker {
    // ===== 状态 =====
    uint256 public challengePeriod;
    uint256 public dailyLimit;
    uint256 public extendedDelay; // 触发限额后的额外延时

    uint256 private _nextRequestId;
    mapping(uint256 => WithdrawalRequest) private _requests;
    mapping(address => uint256[]) private _userPendingIds;
    mapping(uint256 => uint256) private _userPendingIndex; // requestId => index+1 in user's array

    // 每日限额追踪
    uint256 public currentDayStart;
    uint256 public currentDayWithdrawn;

    // 被标记的请求延长延时
    mapping(uint256 => uint256) public flaggedExtendedUntil;

    // ===== 事件与错误已在接口定义 =====

    // ===== 构造函数 =====
    constructor(uint256 initialChallengePeriod, uint256 initialDailyLimit) {
        challengePeriod = initialChallengePeriod;
        dailyLimit = initialDailyLimit;
        extendedDelay = 24 hours;
        currentDayStart = block.timestamp;
        _nextRequestId = 1;
    }

    // ===== 外部函数 =====

    function requestWithdrawal(uint256 amount) external virtual override whenNotPaused returns (uint256 requestId) {
        if (amount == 0) revert WithdrawalQueue__ZeroAmount();

        // 检查用户余额（由子类实现 _balanceOf / _lockFunds）
        if (_balanceOf(msg.sender) < amount) {
            revert WithdrawalQueue__InsufficientBalance(amount, _balanceOf(msg.sender));
        }

        // 检查熔断器金额限制
        _checkAmountAllowed(amount);

        // 重置每日周期
        if (block.timestamp >= currentDayStart + 1 days) {
            currentDayStart = block.timestamp;
            currentDayWithdrawn = 0;
        }

        // 检查是否超过每日限额
        bool overLimit = (currentDayWithdrawn + amount > dailyLimit) && dailyLimit > 0;

        // 计算 claimableAfter
        uint256 baseDelay = challengePeriod;
        uint256 extraDelay = 0;
        if (overLimit) {
            extraDelay = extendedDelay;
        }
        // 如果被 Sentinel 标记过（通过地址关联？这里简化为请求级别）
        uint256 claimableAfter = block.timestamp + baseDelay + extraDelay;

        requestId = _nextRequestId++;
        _requests[requestId] = WithdrawalRequest({
            id: requestId,
            requester: msg.sender,
            amount: amount,
            requestedAt: block.timestamp,
            claimableAfter: claimableAfter,
            claimed: false,
            cancelled: false
        });

        // 锁定资金
        _lockFunds(msg.sender, amount);

        // 更新用户 pending 列表
        _userPendingIndex[requestId] = _userPendingIds[msg.sender].length + 1;
        _userPendingIds[msg.sender].push(requestId);

        // 更新每日统计
        currentDayWithdrawn += amount;

        emit WithdrawalRequested(requestId, msg.sender, amount, claimableAfter);
    }

    function claimWithdrawal(uint256 requestId) external virtual override whenNotPaused {
        WithdrawalRequest storage req = _requests[requestId];
        if (req.requester == address(0)) revert WithdrawalQueue__ZeroAmount(); // 无效的ID
        if (req.requester != msg.sender) revert WithdrawalQueue__NotRequester(requestId, msg.sender);
        if (req.claimed) revert WithdrawalQueue__AlreadyClaimed(requestId);
        if (req.cancelled) revert WithdrawalQueue__AlreadyCancelled(requestId);

        uint256 effectiveClaimableAfter = req.claimableAfter;
        uint256 extended = flaggedExtendedUntil[requestId];
        if (extended > effectiveClaimableAfter) {
            effectiveClaimableAfter = extended;
        }

        if (block.timestamp < effectiveClaimableAfter) {
            revert WithdrawalQueue__NotClaimableYet(requestId, effectiveClaimableAfter, block.timestamp);
        }

        req.claimed = true;
        _removeUserPending(req.requester, requestId);

        // 释放并转账
        _releaseAndTransfer(req.requester, req.amount);

        emit WithdrawalClaimed(requestId, req.requester, req.amount);
    }

    function claimWithdrawals(uint256[] calldata requestIds) external override whenNotPaused {
        for (uint256 i = 0; i < requestIds.length; i++) {
            // 为避免一个失败导致全部回滚，这里用 try-catch 模式或逐笔处理
            // 但为了 simplicity 和 gas，我们逐个调用内部逻辑
            _claimSingle(requestIds[i]);
        }
    }

    function cancelWithdrawal(uint256 requestId, string calldata reason) external override onlyRole(EMERGENCY_ROLE) {
        WithdrawalRequest storage req = _requests[requestId];
        if (req.requester == address(0)) revert WithdrawalQueue__ZeroAmount();
        if (req.claimed) revert WithdrawalQueue__AlreadyClaimed(requestId);
        if (req.cancelled) revert WithdrawalQueue__AlreadyCancelled(requestId);

        req.cancelled = true;
        _removeUserPending(req.requester, requestId);

        // 退还锁定资金
        _releaseLocked(req.requester, req.amount);

        emit WithdrawalCancelled(requestId, msg.sender, reason);
    }

    function flagWithdrawal(uint256 requestId, string calldata reason) external override onlyRole(SENTINEL_ROLE) {
        WithdrawalRequest storage req = _requests[requestId];
        if (req.requester == address(0)) revert WithdrawalQueue__ZeroAmount();
        if (req.claimed || req.cancelled) return;

        // 标记后延长 24 小时
        flaggedExtendedUntil[requestId] = block.timestamp + extendedDelay;

        emit WithdrawalFlagged(requestId, msg.sender, reason);
    }

    function setChallengePeriod(uint256 newPeriod) external override onlyRole(PARAM_ROLE) {
        uint256 old = challengePeriod;
        challengePeriod = newPeriod;
        emit ChallengePeriodChanged(old, newPeriod);
    }

    function setDailyLimit(uint256 newLimit) external override onlyRole(PARAM_ROLE) {
        uint256 old = dailyLimit;
        dailyLimit = newLimit;
        emit DailyLimitChanged(old, newLimit);
    }

    function getRequest(uint256 requestId) external view override returns (WithdrawalRequest memory) {
        return _requests[requestId];
    }

    function pendingRequestsOf(address user) external view override returns (uint256[] memory) {
        return _userPendingIds[user];
    }

    function simulateWithdrawal(uint256 amount) external view override returns (
        bool wouldTriggerDelay,
        uint256 estimatedClaimableAfter,
        uint256 remainingDailyLimit
    ) {
        // 检查周期
        uint256 dayStart = currentDayStart;
        uint256 dayWithdrawn = currentDayWithdrawn;
        if (block.timestamp >= dayStart + 1 days) {
            dayStart = block.timestamp;
            dayWithdrawn = 0;
        }

        uint256 remaining = dailyLimit > dayWithdrawn ? dailyLimit - dayWithdrawn : 0;
        bool overLimit = (dayWithdrawn + amount > dailyLimit) && dailyLimit > 0;

        uint256 extra = overLimit ? extendedDelay : 0;
        uint256 claimAfter = block.timestamp + challengePeriod + extra;

        return (overLimit, claimAfter, remaining);
    }

    // ===== 内部函数（供子类实现） =====

    function _balanceOf(address account) internal view virtual returns (uint256);

    function _lockFunds(address account, uint256 amount) internal virtual;

    function _releaseAndTransfer(address account, uint256 amount) internal virtual;

    function _releaseLocked(address account, uint256 amount) internal virtual;

    // ===== 私有函数 =====

    function _claimSingle(uint256 requestId) internal {
        WithdrawalRequest storage req = _requests[requestId];
        if (req.requester != msg.sender) return; // 跳过非自己的
        if (req.claimed || req.cancelled) return;

        uint256 effectiveClaimableAfter = req.claimableAfter;
        uint256 extended = flaggedExtendedUntil[requestId];
        if (extended > effectiveClaimableAfter) {
            effectiveClaimableAfter = extended;
        }

        if (block.timestamp < effectiveClaimableAfter) return; // 跳过未到期的

        req.claimed = true;
        _removeUserPending(req.requester, requestId);
        _releaseAndTransfer(req.requester, req.amount);

        emit WithdrawalClaimed(requestId, req.requester, req.amount);
    }

    function _removeUserPending(address user, uint256 requestId) internal {
        uint256 indexPlusOne = _userPendingIndex[requestId];
        if (indexPlusOne == 0) return;

        uint256 index = indexPlusOne - 1;
        uint256[] storage ids = _userPendingIds[user];
        uint256 lastIndex = ids.length - 1;

        if (index != lastIndex) {
            uint256 lastId = ids[lastIndex];
            ids[index] = lastId;
            _userPendingIndex[lastId] = index + 1;
        }

        ids.pop();
        delete _userPendingIndex[requestId];
    }
}
