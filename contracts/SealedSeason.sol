// SPDX-License-Identifier: BSD-3-Clause-Clear
pragma solidity ^0.8.27;

import {FHE, ebool, euint8, euint64, euint128, externalEuint64} from "@fhevm/solidity/lib/FHE.sol";
import {ZamaBscConfig} from "@fhevm/solidity/config/ZamaConfig.sol";
import {IERC7984} from "@openzeppelin/confidential-contracts/interfaces/IERC7984.sol";

/// @notice Confidential incentive vault over an ERC-7984 token. Users deposit encrypted amounts. Rewards from a
/// pre-funded pool are split by points P = w1*min(acc,c1) + (acc >= minAcc ? w2*min(c2,checkins) + (held ? w3 : 0) : 0),
/// where the weights w, caps c and thresholds t stay encrypted until the season is over. The operator never gets ACL on the
/// weights, which are drawn on-chain in public ranges. Unaudited.
/// @dev Units: `acc` is token base units x seconds. Overflow limit, not enforced: a user's balance x season length
/// must stay below 2^64. A wrapped acc can only lower that user's own points because `min(acc, c1)` bounds them.
/// The constructor guarantees maxParticipants * (max points per user) < 2^64, so the total cannot overflow.
contract SealedSeason is ZamaBscConfig {
    IERC7984 public immutable token;
    address public immutable operator;
    uint64 public immutable start;
    uint64 public immutable end;
    uint64 public immutable epochLen;
    uint64 public immutable pool;
    uint64 public immutable numEpochs;
    uint64 public immutable minAcc;
    uint64 public immutable maxC1;
    uint32 public immutable maxParticipants;
    uint256 public constant RESCUE_DELAY = 7 days;

    uint64[3] public base;
    uint8[3] public k;

    bool public setupDone;
    bool public poolFunded;
    bool public revealRequested;
    bool public revealed;
    bool public rewardsEnabled;

    address[] public participants;
    uint256 public finalizedCount;

    mapping(address => bool) public isParticipant;
    mapping(address => bool) public held;
    mapping(address => bool) public finalized;
    mapping(address => bool) public claimed;
    mapping(address => uint64) public checkins;
    mapping(address => uint64) public lastRefreshEpoch; // epoch + 1, 0 = never

    mapping(address => uint64) private _last;
    mapping(address => euint64) private _bal;
    mapping(address => euint64) private _acc;
    mapping(address => euint8) private _tier;
    mapping(address => euint64) private _points;
    mapping(address => euint64) private _reward;

    euint64[3] private _w;
    euint64[2] private _c;
    euint64[3] private _t;
    euint64 private _total;
    euint64 private _funded;

    uint64[3] public revealedWeights;
    uint64[2] public revealedCaps;
    uint64[3] public revealedThresholds;
    uint64 public totalClear;
    uint64 public fundedClear;

    event Setup();
    event PoolFunded();
    event Deposited(address indexed user);
    event Withdrawn(address indexed user);
    event TierRefreshed(address indexed user, uint64 epoch);
    event Finalized(address indexed user);
    event RevealRequested();
    event Revealed(uint64[3] weights, uint64 total);
    event Claimed(address indexed user);
    event EmergencyWithdrawn(address indexed user);

    error BadConfig();
    error NotOperator();
    error AlreadySetup();
    error NotSetup();
    error AlreadyFunded();
    error NotReady();
    error OutsideWindow();
    error NotEnded();
    error NotParticipant();
    error AlreadyRefreshed();
    error NotAllFinalized();
    error AlreadyRequested();
    error NotRequested();
    error AlreadyRevealed();
    error NotRevealed();
    error AlreadyClaimed();
    error ParticipantCapReached();
    error RescueNotOpen();

    modifier onlyOperator() {
        if (msg.sender != operator) revert NotOperator();
        _;
    }

    modifier beforeStart() {
        if (block.timestamp >= start) revert OutsideWindow();
        _;
    }

    modifier inWindow() {
        if (block.timestamp < start || block.timestamp >= end) revert OutsideWindow();
        _;
    }

    modifier onlyParticipant() {
        if (!isParticipant[msg.sender]) revert NotParticipant();
        _;
    }

    constructor(
        address token_,
        uint64 start_,
        uint64 end_,
        uint64 epochLen_,
        uint64 pool_,
        uint64[3] memory base_,
        uint8[3] memory k_,
        uint64 minAcc_,
        uint64 maxC1_,
        uint32 maxParticipants_
    ) {
        if (token_ == address(0) || start_ >= end_ || epochLen_ == 0 || (end_ - start_) % epochLen_ != 0 || pool_ == 0
            || minAcc_ == 0) {
            revert BadConfig();
        }
        for (uint256 i; i < 3; ++i) {
            if (base_[i] == 0 || k_[i] == 0 || k_[i] > 16) revert BadConfig();
            // base + rand must not wrap in uint64 (matters when maxC1_ == 0 leaves perUserMax small)
            if (uint256(base_[i]) + (uint256(1) << k_[i]) - 1 >= 2 ** 64) revert BadConfig();
        }
        uint64 numEpochs_ = (end_ - start_) / epochLen_;
        // largest weight (base + 2^k - 1) times its largest term, summed: the most points one user can hold
        uint256 perUserMax = (uint256(base_[0]) + (uint256(1) << k_[0]) - 1) * maxC1_
            + (uint256(base_[1]) + (uint256(1) << k_[1]) - 1) * numEpochs_
            + (uint256(base_[2]) + (uint256(1) << k_[2]) - 1);
        if (maxParticipants_ == 0 || uint256(maxParticipants_) * perUserMax >= 2 ** 64) revert BadConfig();
        token = IERC7984(token_);
        operator = msg.sender;
        start = start_;
        end = end_;
        epochLen = epochLen_;
        pool = pool_;
        numEpochs = numEpochs_;
        minAcc = minAcc_;
        maxC1 = maxC1_;
        maxParticipants = maxParticipants_;
        base = base_;
        k = k_;
    }

    // ---- operator ----

    /// @notice Store the encrypted caps and thresholds and draw the weights. Once, before the season starts.
    function setup(
        externalEuint64[2] calldata caps,
        externalEuint64[3] calldata thresholds,
        bytes calldata proof
    ) external onlyOperator beforeStart {
        if (setupDone) revert AlreadySetup();
        setupDone = true;

        euint64[3] memory w = _drawWeights();
        for (uint256 i; i < 3; ++i) {
            FHE.allowThis(w[i]);
            _w[i] = w[i];
            euint64 t = FHE.fromExternal(thresholds[i], proof);
            FHE.allowThis(t);
            _t[i] = t;
        }
        for (uint256 i; i < 2; ++i) {
            euint64 c = FHE.fromExternal(caps[i], proof);
            if (i == 0) c = FHE.min(c, maxC1);
            FHE.allowThis(c);
            _c[i] = c;
        }
        euint64 total = FHE.asEuint64(0);
        FHE.allowThis(total);
        _total = total;
        emit Setup();
    }

    /// @dev Weights are never allowed to anyone but this contract. Overridden in tests only.
    function _drawWeights() internal virtual returns (euint64[3] memory w) {
        for (uint256 i; i < 3; ++i) {
            w[i] = FHE.add(FHE.randEuint64(uint64(1) << k[i]), base[i]);
        }
    }

    /// @notice Pull `pool` from the operator. The operator must have called token.setOperator(this, until). If the
    /// operator is short the token moves 0, `funded` decrypts to 0 and rewards are disabled at reveal.
    function fundPool() external onlyOperator beforeStart {
        if (!setupDone) revert NotSetup();
        if (poolFunded) revert AlreadyFunded();
        poolFunded = true;

        euint64 amt = FHE.asEuint64(pool);
        FHE.allowTransient(amt, address(token));
        euint64 f = token.confidentialTransferFrom(operator, address(this), amt);
        FHE.allowThis(f);
        _funded = f;
        emit PoolFunded();
    }

    // ---- user ----

    /// @notice Deposit an encrypted amount. The caller must have called token.setOperator(this, until).
    function deposit(externalEuint64 amount, bytes calldata proof) external inWindow {
        if (!setupDone || !poolFunded) revert NotReady();
        euint64 x = FHE.fromExternal(amount, proof);

        euint64 bal;
        if (!isParticipant[msg.sender]) {
            if (participants.length >= maxParticipants) revert ParticipantCapReached();
            isParticipant[msg.sender] = true;
            held[msg.sender] = true;
            participants.push(msg.sender);
            _last[msg.sender] = uint64(block.timestamp);
            bal = FHE.asEuint64(0);
            euint64 acc = FHE.asEuint64(0);
            FHE.allowThis(acc);
            FHE.allow(acc, msg.sender);
            _acc[msg.sender] = acc;
        } else {
            _accrue(msg.sender);
            bal = _bal[msg.sender];
        }

        FHE.allowTransient(x, address(token));
        euint64 got = token.confidentialTransferFrom(msg.sender, address(this), x);
        bal = FHE.add(bal, got);
        _setBal(msg.sender, bal);
        emit Deposited(msg.sender);
    }

    /// @notice Withdraw up to `amount`; larger requests clamp to the balance. Any withdraw clears `held`.
    function withdraw(externalEuint64 amount, bytes calldata proof) external inWindow onlyParticipant {
        euint64 x = FHE.fromExternal(amount, proof);
        _accrue(msg.sender);
        euint64 bal = _bal[msg.sender];
        euint64 y = FHE.select(FHE.le(x, bal), x, bal);
        _setBal(msg.sender, FHE.sub(bal, y));
        held[msg.sender] = false;

        FHE.allowTransient(y, address(token));
        token.confidentialTransfer(msg.sender, y);
        emit Withdrawn(msg.sender);
    }

    /// @notice Public check-in, once per epoch. Updates the user's encrypted tier.
    function refreshTier() external inWindow onlyParticipant {
        uint64 e = epoch();
        if (lastRefreshEpoch[msg.sender] == e + 1) revert AlreadyRefreshed();
        lastRefreshEpoch[msg.sender] = e + 1;
        _accrue(msg.sender);
        checkins[msg.sender] += 1;

        euint64 p = _score(msg.sender);
        euint8 tier = FHE.asEuint8(FHE.ge(p, _t[0]));
        tier = FHE.add(tier, FHE.asEuint8(FHE.ge(p, _t[1])));
        tier = FHE.add(tier, FHE.asEuint8(FHE.ge(p, _t[2])));
        FHE.allowThis(tier);
        FHE.allow(tier, msg.sender);
        _tier[msg.sender] = tier;
        emit TierRefreshed(msg.sender, e);
    }

    /// @notice After the season, compute final points for `users`. Anyone may call. Skips non-participants and
    /// users already finalized, so finalizedCount cannot exceed the participant count.
    function finalize(address[] calldata users) external {
        if (block.timestamp < end) revert NotEnded();
        euint64 total = _total;
        for (uint256 i; i < users.length; ++i) {
            address u = users[i];
            if (!isParticipant[u] || finalized[u]) continue;
            finalized[u] = true;
            finalizedCount += 1;
            _accrue(u);
            euint64 p = _score(u);
            FHE.allowThis(p);
            _points[u] = p;
            total = FHE.add(total, p);
            emit Finalized(u);
        }
        FHE.allowThis(total);
        _total = total;
    }

    /// @notice Once, after every participant is finalized. Makes the sealed parameters, the total and the funded
    /// amount publicly decryptable.
    function requestReveal() external {
        if (block.timestamp < end) revert NotEnded();
        if (!poolFunded || finalizedCount != participants.length) revert NotAllFinalized();
        if (revealRequested) revert AlreadyRequested();
        revealRequested = true;
        bytes32[] memory hs = revealHandles();
        for (uint256 i; i < hs.length; ++i) {
            FHE.makePubliclyDecryptable(euint64.wrap(hs[i]));
        }
        emit RevealRequested();
    }

    /// @notice Handles in reveal order: w1,w2,w3,c1,c2,t1,t2,t3,total,funded.
    function revealHandles() public view returns (bytes32[] memory hs) {
        hs = new bytes32[](10);
        for (uint256 i; i < 3; ++i) {
            hs[i] = euint64.unwrap(_w[i]);
            hs[5 + i] = euint64.unwrap(_t[i]);
        }
        hs[3] = euint64.unwrap(_c[0]);
        hs[4] = euint64.unwrap(_c[1]);
        hs[8] = euint64.unwrap(_total);
        hs[9] = euint64.unwrap(_funded);
    }

    /// @notice Publish the KMS-signed cleartexts of `revealHandles()`. Once.
    function submitReveal(bytes calldata cleartexts, bytes calldata proof) external {
        if (!revealRequested) revert NotRequested();
        if (revealed) revert AlreadyRevealed();
        FHE.checkSignatures(revealHandles(), cleartexts, proof);
        revealed = true;

        uint64[10] memory v = abi.decode(cleartexts, (uint64[10]));
        for (uint256 i; i < 3; ++i) {
            revealedWeights[i] = v[i];
            revealedThresholds[i] = v[5 + i];
        }
        revealedCaps[0] = v[3];
        revealedCaps[1] = v[4];
        totalClear = v[8];
        fundedClear = v[9];

        rewardsEnabled = fundedClear == pool && totalClear > 0;
        emit Revealed(revealedWeights, totalClear);
    }

    /// @notice Return principal and, if rewards are enabled, floor(P * pool / total).
    function claim() external onlyParticipant {
        if (!revealed) revert NotRevealed();
        if (claimed[msg.sender]) revert AlreadyClaimed();
        claimed[msg.sender] = true;

        euint64 reward;
        if (rewardsEnabled) {
            euint128 num = FHE.mul(FHE.asEuint128(_points[msg.sender]), uint128(pool));
            reward = FHE.asEuint64(FHE.div(num, uint128(totalClear)));
        } else {
            reward = FHE.asEuint64(0);
        }
        FHE.allowThis(reward);
        FHE.allow(reward, msg.sender);
        _reward[msg.sender] = reward;

        euint64 payout = FHE.add(reward, _bal[msg.sender]);
        _setBal(msg.sender, FHE.asEuint64(0));
        FHE.allowTransient(payout, address(token));
        token.confidentialTransfer(msg.sender, payout);
        emit Claimed(msg.sender);
    }

    /// @notice Escape hatch if the reveal never happens: from end + RESCUE_DELAY, a participant who has not claimed
    /// gets their principal back and forfeits the reward. Reverts once the reveal is submitted (use `claim`).
    function emergencyWithdraw() external onlyParticipant {
        if (revealed) revert AlreadyRevealed();
        if (block.timestamp < uint256(end) + RESCUE_DELAY) revert RescueNotOpen();
        if (claimed[msg.sender]) revert AlreadyClaimed();
        claimed[msg.sender] = true;

        euint64 bal = _bal[msg.sender];
        _setBal(msg.sender, FHE.asEuint64(0));
        FHE.allowTransient(bal, address(token));
        token.confidentialTransfer(msg.sender, bal);
        emit EmergencyWithdrawn(msg.sender);
    }

    // ---- views ----

    function epoch() public view returns (uint64) {
        if (block.timestamp < start || block.timestamp >= end) revert OutsideWindow();
        return (uint64(block.timestamp) - start) / epochLen;
    }

    function participantCount() external view returns (uint256) {
        return participants.length;
    }

    function balanceHandle(address u) external view returns (euint64) {
        return _bal[u];
    }

    function accHandle(address u) external view returns (euint64) {
        return _acc[u];
    }

    function tierHandle(address u) external view returns (euint8) {
        return _tier[u];
    }

    function pointsHandle(address u) external view returns (euint64) {
        return _points[u];
    }

    function rewardHandle(address u) external view returns (euint64) {
        return _reward[u];
    }

    function weightHandle(uint256 i) external view returns (euint64) {
        return _w[i];
    }

    function fundedHandle() external view returns (euint64) {
        return _funded;
    }

    function totalHandle() external view returns (euint64) {
        return _total;
    }

    // ---- internal ----

    /// @dev acc += bal * dt up to min(now, end). Handles are re-granted to this contract and the user on update.
    function _accrue(address u) internal {
        uint64 nowT = uint64(block.timestamp < end ? block.timestamp : end);
        uint64 dt = nowT - _last[u];
        if (dt == 0) return;
        _last[u] = nowT;
        euint64 acc = FHE.add(_acc[u], FHE.mul(_bal[u], dt));
        FHE.allowThis(acc);
        FHE.allow(acc, u);
        _acc[u] = acc;
    }

    function _setBal(address u, euint64 bal) internal {
        FHE.allowThis(bal);
        FHE.allow(bal, u);
        _bal[u] = bal;
    }

    function _score(address u) internal returns (euint64 p) {
        p = FHE.mul(_w[0], FHE.min(_acc[u], _c[0]));
        euint64 g = FHE.mul(_w[1], FHE.min(_c[1], checkins[u]));
        if (held[u]) g = FHE.add(g, _w[2]);
        p = FHE.add(p, FHE.select(FHE.ge(_acc[u], minAcc), g, FHE.asEuint64(0)));
    }
}
