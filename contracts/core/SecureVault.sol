// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import "./SecureProtocol.sol";
import "../libraries/DefenderLib.sol";

/**
 * @title SecureVault
 * @dev 基于 SecureProtocol 的安全金库示例。
 *      演示如何集成 CodeDefender 安全模块。
 *      - 存款：即时到账
 *      - 提现：必须经过异步队列（Request -> Challenge -> Claim）
 *      - 参数变更：必须通过时间锁
 *      - 异常检测：Sentinel 可标记可疑提现，自动延长延时
 *      - 即使黑客获得管理员私钥，也无法瞬间提空资金
 */
contract SecureVault is SecureProtocol {
    using DefenderLib for uint256;

    // ===== 状态 =====
    mapping(address => uint256) private _balances;
    mapping(address => uint256) private _locked;
    uint256 public totalDeposits;

    // 利率参数（通过时间锁修改）
    uint256 public interestRateBps; // 基点

    // ===== 事件 =====
    event Deposited(address indexed user, uint256 amount);
    event InterestRateChanged(uint256 oldRate, uint256 newRate);

    // ===== 构造函数 =====
    constructor()
        SecureProtocol(
            6 hours,    // challengePeriod: 6 小时观察期
            100 ether,  // dailyLimit: 每日限额 100 ETH
            24 hours    // timelockDelay: 参数变更需 24 小时
        )
    {}

    // ===== 存款 =====
    function deposit() external payable whenNotPaused {
        if (msg.value == 0) revert WithdrawalQueue__ZeroAmount();

        _balances[msg.sender] += msg.value;
        totalDeposits += msg.value;

        emit Deposited(msg.sender, msg.value);
    }

    // ===== 利率调整（通过时间锁） =====
    /**
     * @dev 直接修改利率（仅时间锁合约自身可调用）。
     */
    function setInterestRate(uint256 newRateBps) external {
        if (msg.sender != address(this)) {
            revert AccessControlPlus__Unauthorized(bytes32(0), msg.sender);
        }
        uint256 old = interestRateBps;
        interestRateBps = newRateBps;
        emit InterestRateChanged(old, newRateBps);
    }

    /**
     * @dev 提交利率修改到时间锁。
     */
    function proposeInterestRateChange(uint256 newRateBps, string calldata description)
        external
        onlyRole(PARAM_ROLE)
        returns (bytes32 id)
    {
        bytes memory data = abi.encodeWithSelector(this.setInterestRate.selector, newRateBps);
        id = this.propose(address(this), data, description);
    }

    // ===== 查询 =====
    function balanceOf(address account) external view returns (uint256) {
        return _balances[account];
    }

    function lockedOf(address account) external view returns (uint256) {
        return _locked[account];
    }

    function availableBalance(address account) external view returns (uint256) {
        return _balances[account] - _locked[account];
    }

    // ===== SecureProtocol 抽象函数实现 =====

    function _balanceOf(address account) internal view override returns (uint256) {
        return _balances[account];
    }

    function _lockFunds(address account, uint256 amount) internal override {
        _locked[account] += amount;
    }

    function _releaseAndTransfer(address account, uint256 amount) internal override {
        _locked[account] -= amount;
        _balances[account] -= amount;
        totalDeposits -= amount;

        (bool success, ) = payable(account).call{value: amount}("");
        if (!success) revert WithdrawalQueue__TransferFailed(account, amount);
    }

    function _releaseLocked(address account, uint256 amount) internal override {
        _locked[account] -= amount;
    }

    // ===== 不变性检查示例（供 Sentinel 调用） =====
    function checkInvariant() external view returns (bool) {
        return address(this).balance >= totalDeposits;
    }

    // ===== 接收 ETH =====
    receive() external payable {
        if (msg.value > 0) {
            _balances[msg.sender] += msg.value;
            totalDeposits += msg.value;
            emit Deposited(msg.sender, msg.value);
        }
    }
}
