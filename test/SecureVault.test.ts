import hre from "hardhat";
import { parseEther, keccak256, stringToHex, getAddress } from "viem";
import { describe, it } from "node:test";
import { use, expect } from "chai";
import chaiAsPromised from "chai-as-promised";
use(chaiAsPromised);
import type { NetworkConnection } from "hardhat/types/network";

async function deployFixture(network: NetworkConnection) {
  const { viem, networkHelpers } = network;
  const [owner, user1, user2, emergency, sentinel, paramAdmin, governor] =
    await viem.getWalletClients();

  const contract = await viem.deployContract("SecureVault", [], {
    client: { wallet: owner },
  });

  const GOVERNOR_ROLE = keccak256(stringToHex("GOVERNOR_ROLE"));
  const EMERGENCY_ROLE = keccak256(stringToHex("EMERGENCY_ROLE"));
  const PARAM_ROLE = keccak256(stringToHex("PARAM_ROLE"));
  const SENTINEL_ROLE = keccak256(stringToHex("SENTINEL_ROLE"));
  const DEFAULT_ADMIN_ROLE =
    "0x0000000000000000000000000000000000000000000000000000000000000000";

  await contract.write.initializeSecurity(
    [governor.account.address, 6n * 3600n, parseEther("100"), 24n * 3600n],
    { account: owner.account }
  );

  const publicClient = await viem.getPublicClient();
  return {
    contract,
    owner,
    user1,
    user2,
    emergency,
    sentinel,
    paramAdmin,
    governor,
    GOVERNOR_ROLE,
    EMERGENCY_ROLE,
    PARAM_ROLE,
    SENTINEL_ROLE,
    DEFAULT_ADMIN_ROLE,
    viem,
    networkHelpers,
    publicClient,
  };
}

describe("SecureVault (CodeDefender)", () => {
  it("should initialize with correct parameters", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    const challengePeriod = await f.contract.read.challengePeriod();
    const dailyLimit = await f.contract.read.dailyLimit();
    const delay = await f.contract.read.delay();
    expect(challengePeriod).to.equal(6n * 3600n);
    expect(dailyLimit).to.equal(parseEther("100"));
    expect(delay).to.equal(24n * 3600n);
  });

  it("should not allow double initialization", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    await expect(
      f.contract.write.initializeSecurity(
        [f.governor.account.address, 6n * 3600n, parseEther("100"), 24n * 3600n],
        { account: f.owner.account }
      )
    ).to.be.rejected;
  });

  it("should grant and revoke roles by governor", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    await f.contract.write.grantRole([f.EMERGENCY_ROLE, f.emergency.account.address], {
      account: f.governor.account,
    });
    const hasRole = await f.contract.read.hasRole([
      f.EMERGENCY_ROLE,
      f.emergency.account.address,
    ]);
    expect(hasRole).to.be.true;

    await f.contract.write.revokeRole([f.EMERGENCY_ROLE, f.emergency.account.address], {
      account: f.governor.account,
    });
    const hasRoleAfter = await f.contract.read.hasRole([
      f.EMERGENCY_ROLE,
      f.emergency.account.address,
    ]);
    expect(hasRoleAfter).to.be.false;
  });

  it("should support ephemeral roles", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    const currentBlock = BigInt(await f.networkHelpers.time.latestBlock());
    const expiryBlock = currentBlock + 100n;

    await f.contract.write.grantEphemeralRole(
      [f.EMERGENCY_ROLE, f.emergency.account.address, expiryBlock],
      { account: f.governor.account }
    );

    const valid = await f.contract.read.isEphemeralRoleValid([
      f.EMERGENCY_ROLE,
      f.emergency.account.address,
    ]);
    expect(valid).to.be.true;
  });

  it("should reject unauthorized role management", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    await expect(
      f.contract.write.grantRole([f.EMERGENCY_ROLE, f.emergency.account.address], {
        account: f.user1.account,
      })
    ).to.be.rejected;
  });

  it("should accept deposits and update balances", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    await f.contract.write.deposit({
      value: parseEther("10"),
      account: f.user1.account,
    });
    const balance = await f.contract.read.balanceOf([f.user1.account.address]);
    expect(balance).to.equal(parseEther("10"));
  });

  it("should create a withdrawal request", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    await f.contract.write.deposit({ value: parseEther("10"), account: f.user1.account });
    await f.contract.write.requestWithdrawal([parseEther("5")], {
      account: f.user1.account,
    });
    const request = await f.contract.read.getRequest([1n]);
    expect(getAddress(request.requester as `0x${string}`)).to.equal(getAddress(f.user1.account.address));
    expect(request.amount).to.equal(parseEther("5"));
    expect(request.claimed).to.be.false;
  });

  it("should NOT allow immediate claim before challenge period", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    await f.contract.write.deposit({ value: parseEther("10"), account: f.user1.account });
    await f.contract.write.requestWithdrawal([parseEther("5")], {
      account: f.user1.account,
    });
    await expect(
      f.contract.write.claimWithdrawal([1n], { account: f.user1.account })
    ).to.be.rejected;
  });

  it("should allow claim after challenge period passes", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    await f.contract.write.deposit({ value: parseEther("10"), account: f.user1.account });
    await f.contract.write.requestWithdrawal([parseEther("5")], {
      account: f.user1.account,
    });

    await f.networkHelpers.time.increase(7 * 3600);
    await f.contract.write.claimWithdrawal([1n], { account: f.user1.account });
    const request = await f.contract.read.getRequest([1n]);
    expect(request.claimed).to.be.true;
  });

  it("should allow EMERGENCY_ROLE to cancel suspicious withdrawal", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    await f.contract.write.grantRole([f.EMERGENCY_ROLE, f.emergency.account.address], {
      account: f.governor.account,
    });
    await f.contract.write.deposit({ value: parseEther("10"), account: f.user1.account });
    await f.contract.write.requestWithdrawal([parseEther("5")], {
      account: f.user1.account,
    });
    await f.contract.write.cancelWithdrawal([1n, "Suspicious activity"], {
      account: f.emergency.account,
    });
    const request = await f.contract.read.getRequest([1n]);
    expect(request.cancelled).to.be.true;
    const locked = await f.contract.read.lockedOf([f.user1.account.address]);
    expect(locked).to.equal(0n);
  });

  it("should extend delay when Sentinel flags withdrawal", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    await f.contract.write.grantRole([f.SENTINEL_ROLE, f.sentinel.account.address], {
      account: f.governor.account,
    });
    await f.contract.write.deposit({ value: parseEther("10"), account: f.user1.account });
    await f.contract.write.requestWithdrawal([parseEther("5")], {
      account: f.user1.account,
    });

    // 5 hours: not enough
    await f.networkHelpers.time.increase(5 * 3600);
    await expect(
      f.contract.write.claimWithdrawal([1n], { account: f.user1.account })
    ).to.be.rejected;

    // Sentinel flags -> extends 24h
    await f.contract.write.flagWithdrawal([1n, "Large unusual withdrawal"], {
      account: f.sentinel.account,
    });

    // 2 more hours (total 7h) but now extended by 24h -> should still fail
    await f.networkHelpers.time.increase(2 * 3600);
    await expect(
      f.contract.write.claimWithdrawal([1n], { account: f.user1.account })
    ).to.be.rejected;

    // Fast forward 24 more hours -> should succeed
    await f.networkHelpers.time.increase(24 * 3600);
    await f.contract.write.claimWithdrawal([1n], { account: f.user1.account });
    const request = await f.contract.read.getRequest([1n]);
    expect(request.claimed).to.be.true;
  });

  it("should enforce daily limit and trigger extended delay", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    await f.contract.write.setDailyLimit([parseEther("3")], {
      account: f.governor.account,
    });
    await f.contract.write.deposit({ value: parseEther("10"), account: f.user1.account });

    // Simulate 2 ETH -> within limit
    const sim = await f.contract.read.simulateWithdrawal([parseEther("2")]);
    expect(sim[0]).to.be.false;

    // Request 2 ETH
    await f.contract.write.requestWithdrawal([parseEther("2")], {
      account: f.user1.account,
    });

    // Simulate another 2 ETH -> now over limit
    const sim2 = await f.contract.read.simulateWithdrawal([parseEther("2")]);
    expect(sim2[0]).to.be.true;

    await f.contract.write.requestWithdrawal([parseEther("2")], {
      account: f.user1.account,
    });
    const req2 = await f.contract.read.getRequest([2n]);
    const expectedAfter = req2.requestedAt + 6n * 3600n + 24n * 3600n;
    expect(req2.claimableAfter).to.equal(expectedAfter);
  });

  it("should trip circuit to emergency and block operations", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    await f.contract.write.grantRole([f.EMERGENCY_ROLE, f.emergency.account.address], {
      account: f.governor.account,
    });
    await f.contract.write.tripCircuit([3n, "Price manipulation detected"], {
      account: f.emergency.account,
    });
    const level = await f.contract.read.currentLevel();
    expect(level).to.equal(3);
    await expect(
      f.contract.write.deposit({ value: parseEther("1"), account: f.user1.account })
    ).to.be.rejected;
  });

  it("should allow governor to reset circuit", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    await f.contract.write.grantRole([f.EMERGENCY_ROLE, f.emergency.account.address], {
      account: f.governor.account,
    });
    await f.contract.write.tripCircuit([3n, "Attack"], { account: f.emergency.account });
    await f.contract.write.resetCircuit({ account: f.governor.account });
    const level = await f.contract.read.currentLevel();
    expect(level).to.equal(0);
  });

  it("should restrict large withdrawals in Level1", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    await f.contract.write.grantRole([f.EMERGENCY_ROLE, f.emergency.account.address], {
      account: f.governor.account,
    });
    await f.contract.write.deposit({ value: parseEther("50"), account: f.user1.account });
    await f.contract.write.tripCircuit([1n, "High volatility"], {
      account: f.emergency.account,
    });
    await f.contract.write.setLevel1MaxAmount([parseEther("1")], {
      account: f.governor.account,
    });
    await expect(
      f.contract.write.requestWithdrawal([parseEther("5")], { account: f.user1.account })
    ).to.be.rejected;
  });

  it("should propose, then execute after delay", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    const tx = await f.contract.write.propose(
      [f.contract.address, "0x", "Test operation"],
      { account: f.governor.account }
    );

    const receipt = await f.publicClient.waitForTransactionReceipt({ hash: tx });
    expect(receipt.logs.length).to.be.greaterThan(0);
    const opId = receipt.logs[0].topics[1];

    const readyBefore = await f.contract.read.isReady([opId]);
    expect(readyBefore).to.be.false;

    await f.networkHelpers.time.increase(25 * 3600);
    const readyAfter = await f.contract.read.isReady([opId]);
    expect(readyAfter).to.be.true;

    await f.contract.write.execute([opId], { account: f.user1.account });
    const operation = await f.contract.read.getOperation([opId]);
    expect(operation.executed).to.be.true;
  });

  it("should allow governor to cancel operation", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    const tx = await f.contract.write.propose(
      [f.contract.address, "0x", "Test operation to cancel"],
      { account: f.governor.account }
    );
    const receipt = await f.publicClient.waitForTransactionReceipt({ hash: tx });
    const opId = receipt.logs[0].topics[1];
    await f.contract.write.cancel([opId, "Community veto"], { account: f.governor.account });
    const operation = await f.contract.read.getOperation([opId]);
    expect(operation.cancelled).to.be.true;
  });

  it("should blacklist addresses", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    await f.contract.write.grantRole([f.SENTINEL_ROLE, f.sentinel.account.address], {
      account: f.governor.account,
    });
    await f.contract.write.setBlacklist([f.user1.account.address, true], {
      account: f.sentinel.account,
    });
    const blacklisted = await f.contract.read.isBlacklisted([f.user1.account.address]);
    expect(blacklisted).to.be.true;
  });

  it("should force 24h+ delay even if hacker gets admin key", async () => {
    const { networkHelpers } = await hre.network.connect();
    const f = await networkHelpers.loadFixture(deployFixture);
    await f.contract.write.deposit({ value: parseEther("50"), account: f.user1.account });

    // Hacker gets GOVERNOR_ROLE
    const hacker = f.user2;
    await f.contract.write.grantRole([f.GOVERNOR_ROLE, hacker.account.address], {
      account: f.governor.account,
    });

    // Hacker tries to immediately change critical params via timelock
    const tx = await f.contract.write.propose(
      [f.contract.address, "0x", "Hacker attempt"],
      { account: hacker.account }
    );
    const receipt = await f.publicClient.waitForTransactionReceipt({ hash: tx });
    const opId = receipt.logs[0].topics[1];

    // Immediate execution fails (timelock = 24h)
    await expect(
      f.contract.write.execute([opId], { account: hacker.account })
    ).to.be.rejected;

    // Even if hacker proposes to drain via withdrawal, they still must wait challenge period
    await f.contract.write.requestWithdrawal([parseEther("50")], {
      account: f.user1.account,
    });
    const req = await f.contract.read.getRequest([1n]);
    const minWait = req.claimableAfter - req.requestedAt;
    expect(minWait).to.be.at.least(6n * 3600n);

    // Community (governor) can cancel the operation during timelock
    await f.contract.write.cancel([opId, "Hacker detected"], { account: f.governor.account });
    const op = await f.contract.read.getOperation([opId]);
    expect(op.cancelled).to.be.true;
  });
});
