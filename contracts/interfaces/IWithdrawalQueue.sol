// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

/**
 * @title IWithdrawalQueue
 * @dev 两阶段异步提现接口：Request -> Challenge Period -> Claim。
 *      防止闪电贷攻击和瞬间排空资金。
 */
interface IWithdrawalQueue {
    // ===== 结构体 =====
    struct WithdrawalRequest {
        uint256 id;
        address requester;
        uint256 amount;
        uint256 requestedAt;      // 请求时间（block.timestamp）
        uint256 claimableAfter;   // 最早可领取时间
        bool claimed;
        bool cancelled;
    }

    // ===== 事件 =====
    event WithdrawalRequested(
        uint256 indexed id,
        address indexed requester,
        uint256 amount,
        uint256 claimableAfter
    );
    event WithdrawalClaimed(uint256 indexed id, address indexed requester, uint256 amount);
    event WithdrawalCancelled(uint256 indexed id, address indexed sender, string reason);
    event ChallengePeriodChanged(uint256 oldPeriod, uint256 newPeriod);
    event DailyLimitChanged(uint256 oldLimit, uint256 newLimit);
    event WithdrawalFlagged(uint256 indexed id, address indexed sentinel, string reason);

    // ===== 错误 =====
    error WithdrawalQueue__ZeroAmount();
    error WithdrawalQueue__NotRequester(uint256 id, address sender);
    error WithdrawalQueue__NotClaimableYet(uint256 id, uint256 claimableAfter, uint256 currentTime);
    error WithdrawalQueue__AlreadyClaimed(uint256 id);
    error WithdrawalQueue__AlreadyCancelled(uint256 id);
    error WithdrawalQueue__DailyLimitExceeded(uint256 requested, uint256 remaining);
    error WithdrawalQueue__ExtendedDelayActive(uint256 extendedUntil);
    error WithdrawalQueue__InsufficientBalance(uint256 requested, uint256 available);
    error WithdrawalQueue__TransferFailed(address recipient, uint256 amount);

    // ===== 核心函数 =====

    /**
     * @dev 发起提现请求。资金被锁定，进入观察期。
     * @param amount 提现金额
     * @return requestId 请求ID
     */
    function requestWithdrawal(uint256 amount) external returns (uint256 requestId);

    /**
     * @dev 领取已过观察期的提现。
     * @param requestId 请求ID
     */
    function claimWithdrawal(uint256 requestId) external;

    /**
     * @dev 批量领取提现。
     */
    function claimWithdrawals(uint256[] calldata requestIds) external;

    /**
     * @dev 治理/安全角色取消可疑提现。
     */
    function cancelWithdrawal(uint256 requestId, string calldata reason) external;

    /**
     * @dev 标记可疑提现（Sentinel 调用，不直接取消，但可触发扩展延时）。
     */
    function flagWithdrawal(uint256 requestId, string calldata reason) external;

    /**
     * @dev 设置观察期时长。
     */
    function setChallengePeriod(uint256 newPeriod) external;

    /**
     * @dev 设置每日提现限额。
     */
    function setDailyLimit(uint256 newLimit) external;

    /**
     * @dev 查询指定请求。
     */
    function getRequest(uint256 requestId) external view returns (WithdrawalRequest memory);

    /**
     * @dev 获取用户所有待领取的请求ID。
     */
    function pendingRequestsOf(address user) external view returns (uint256[] memory);

    /**
     * @dev 获取当前周期已用额度。
     */
    function currentDayWithdrawn() external view returns (uint256);

    /**
     * @dev 模拟检查：若现在发起该金额提现，是否会触发额外延时。
     */
    function simulateWithdrawal(uint256 amount) external view returns (
        bool wouldTriggerDelay,
        uint256 estimatedClaimableAfter,
        uint256 remainingDailyLimit
    );
}
