// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/* Use ONLY Zama official library */
import { FHE, ebool, euint64, externalEuint64 } from "@fhevm/solidity/lib/FHE.sol";
/* Sepolia config — gives contract addresses for ACL/KMS/Coprocessor */
import { SepoliaConfig } from "@fhevm/solidity/config/ZamaConfig.sol";

/**
 * @title PrivateInterestMatcher
 * @notice Privacy-preserving dating matcher on FHEVM.
 *         - Users submit an encrypted 64-bit interests bitmask.
 *         - Contract computes matches WITHOUT revealing profiles.
 *         - Two modes:
 *             (1) any-overlap: at least one shared interest;
 *             (2) min-overlap: at least N shared interests (homomorphic popcount).
 *         - Match result (ebool) is decryptable by BOTH users only, unless they both opt-in to make it public.
 */
contract PrivateInterestMatcher is SepoliaConfig {
    /* ───────────────────────
       Version
    ─────────────────────── */
    function version() external pure returns (string memory) {
        return "PrivateInterestMatcher/1.0.0-sepolia";
    }

    /* ───────────────────────
       Events
    ─────────────────────── */
    event ProfileUpdated(address indexed user, bytes32 interestsHandle);
    event MatchComputedAny(address indexed a, address indexed b, bytes32 resultHandle);
    event MatchComputedMin(address indexed a, address indexed b, uint8 minCommon, bytes32 resultHandle);
    event PublicRevealRequested(address indexed requester, address indexed counterparty);
    event PublicRevealed(address indexed a, address indexed b);

    /* ───────────────────────
       Storage
    ─────────────────────── */
    struct Profile { euint64 interests; bool exists; }
    mapping(address => Profile) private _profiles;

    // Pair key (ordered addresses)
    function _pairKey(address x, address y) private pure returns (bytes32) {
        return (x < y) ? keccak256(abi.encodePacked(x, y)) : keccak256(abi.encodePacked(y, x));
    }

    // Stored match results
    mapping(bytes32 => ebool) private _matchAny;                          // any-overlap
    mapping(bytes32 => bool)   private _matchAnyExists;

    mapping(bytes32 => mapping(uint8 => ebool)) private _matchByMin;      // min-overlap
    mapping(bytes32 => mapping(uint8 => bool))   private _matchByMinExists;

    // Double-consent for public reveal
    mapping(bytes32 => mapping(address => bool)) private _publicConsent;  // pairKey => user => consent

    /* ───────────────────────
       Profile API
    ─────────────────────── */

    /**
     * @notice Submit or update your encrypted interests bitmask (euint64).
     * @param interestsExt external handle produced by Relayer SDK (createEncryptedInput)
     * @param proof        attestation from Gateway/Coprocessors (SDK returns it)
     */
    function submitProfile(externalEuint64 interestsExt, bytes calldata proof) external {
        require(proof.length > 0, "Empty proof");

        euint64 interests = FHE.fromExternal(interestsExt, proof);

        // Persist & allow contract to reuse across tx
        _profiles[msg.sender] = Profile({ interests: interests, exists: true });
        FHE.allowThis(interests);

        // Optional: let the user decrypt their own stored value via userDecrypt()
        FHE.allow(interests, msg.sender);

        emit ProfileUpdated(msg.sender, FHE.toBytes32(interests));
    }

    function hasProfile(address user) external view returns (bool) {
        return _profiles[user].exists;
    }

    // Handle to the encrypted interests (readable only if ACL allows; by default only contract & owner)
    function getMyInterestsHandle() external view returns (bytes32) {
        Profile storage p = _profiles[msg.sender];
        return p.exists ? FHE.toBytes32(p.interests) : bytes32(0);
    }

    /* ───────────────────────
       Matching - ANY OVERLAP
    ─────────────────────── */

    /**
     * @notice Compute "do we share at least ONE interest?" with `other`.
     *         Result is ebool; decryptable by both parties (ACL grants).
     */
    function checkAnyOverlap(address other) external returns (ebool res) {
        require(other != address(0) && other != msg.sender, "Bad counterparty");
        require(_profiles[msg.sender].exists && _profiles[other].exists, "Missing profile(s)");

        (address a, address b) = msg.sender < other ? (msg.sender, other) : (other, msg.sender);
        bytes32 key = _pairKey(a, b);

        // Compute overlap and result
        euint64 both = FHE.and(_profiles[a].interests, _profiles[b].interests);
        ebool any = FHE.ne(both, FHE.asEuint64(0));

        // ACL: store & grant decryption to BOTH users and to the contract for reuse
        _matchAny[key] = any;
        _matchAnyExists[key] = true;
        FHE.allowThis(any);
        FHE.allow(any, a);
        FHE.allow(any, b);

        emit MatchComputedAny(a, b, FHE.toBytes32(any));
        return any;
    }

    // Returns stored ANY-overlap result handle (bytes32) if computed earlier
    function getAnyOverlapHandle(address x, address y) external view returns (bytes32) {
        bytes32 key = _pairKey(x, y);
        if (!_matchAnyExists[key]) return bytes32(0);
        return FHE.toBytes32(_matchAny[key]);
    }

    /* ───────────────────────
       Matching - MIN OVERLAP (popcount >= minCommon)
       Note: heavier homomorphic compute; use when really needed.
    ─────────────────────── */

    function checkMinOverlap(address other, uint8 minCommon) external returns (ebool res) {
        require(other != address(0) && other != msg.sender, "Bad counterparty");
        require(_profiles[msg.sender].exists && _profiles[other].exists, "Missing profile(s)");
        require(minCommon > 0 && minCommon <= 64, "minCommon out of range");

        (address a, address b) = msg.sender < other ? (msg.sender, other) : (other, msg.sender);
        bytes32 key = _pairKey(a, b);

        // Compute common bits, then popcount(common) >= minCommon
        euint64 common = FHE.and(_profiles[a].interests, _profiles[b].interests);
        euint64 cnt = _popcount64(common);
        ebool ok = FHE.ge(cnt, FHE.asEuint64(minCommon));

        _matchByMin[key][minCommon] = ok;
        _matchByMinExists[key][minCommon] = true;

        // ACL for both parties + contract
        FHE.allowThis(ok);
        FHE.allow(ok, a);
        FHE.allow(ok, b);

        emit MatchComputedMin(a, b, minCommon, FHE.toBytes32(ok));
        return ok;
    }

    function getMinOverlapHandle(address x, address y, uint8 minCommon) external view returns (bytes32) {
        bytes32 key = _pairKey(x, y);
        if (!_matchByMinExists[key][minCommon]) return bytes32(0);
        return FHE.toBytes32(_matchByMin[key][minCommon]);
    }

    /* ───────────────────────
       Public reveal (optional, requires BOTH consents)
    ─────────────────────── */

    /**
     * @notice Request to make all stored match results for the pair PUBLICLY decryptable (irrevocable).
     *         Both users must call this once. When the second consent arrives, we flip both results to public.
     */
    function requestPublicReveal(address other) external {
        require(other != address(0) && other != msg.sender, "Bad counterparty");
        (address a, address b) = msg.sender < other ? (msg.sender, other) : (other, msg.sender);
        bytes32 key = _pairKey(a, b);

        _publicConsent[key][msg.sender] = true;
        emit PublicRevealRequested(msg.sender, other);

        if (_publicConsent[key][a] && _publicConsent[key][b]) {
            // Make ANY-overlap result public if exists
            if (_matchAnyExists[key]) {
                FHE.makePubliclyDecryptable(_matchAny[key]);
            }
            // Make all MIN-overlap results public if exist (for all minCommon we've seen)
            // We don't know which minCommon values were used; a simple approach is to try a few typical thresholds.
            // If your frontend uses specific minCommon values, expose a small loop of them here.
            // Example: standard thresholds 1..5 (adjust as needed).
            for (uint8 t = 1; t <= 5; t++) {
                if (_matchByMinExists[key][t]) {
                    FHE.makePubliclyDecryptable(_matchByMin[key][t]);
                }
            }
            emit PublicRevealed(a, b);
        }
    }

    /* ───────────────────────
       Internal: homomorphic 64-bit popcount (SWAR)
       Returns euint64 in range [0..64].
    ─────────────────────── */
    function _popcount64(euint64 x) internal returns (euint64) {
    euint64 m1 = FHE.asEuint64(0x5555555555555555);
    euint64 m2 = FHE.asEuint64(0x3333333333333333);
    euint64 m4 = FHE.asEuint64(0x0f0f0f0f0f0f0f0f);

    euint64 c = FHE.sub(x, FHE.and(FHE.shr(x, 1), m1));
    c = FHE.add(FHE.and(c, m2), FHE.and(FHE.shr(c, 2), m2));
    c = FHE.and(FHE.add(c, FHE.shr(c, 4)), m4);
    c = FHE.add(c, FHE.shr(c, 8));
    c = FHE.add(c, FHE.shr(c, 16));
    c = FHE.add(c, FHE.shr(c, 32));

    euint64 res = FHE.and(c, FHE.asEuint64(0x7f));
    FHE.allowThis(res);
    return res;
}

}
