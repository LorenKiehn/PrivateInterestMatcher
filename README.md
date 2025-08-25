# 💘 Private Interest Matcher (ZAMA FHEVM)

Privacy‑preserving dating-style matcher built on **ZAMA’s FHEVM**. Users submit an **encrypted 64‑bit interests bitmask**, and the smart contract checks for matches **without revealing profiles**. Only the two participants can decrypt their match result (unless both later opt to reveal publicly).

> Tech stack: Solidity (FHEVM), Zama Relayer SDK, ethers v6, static HTML/JS.

---

## ✨ Key Features

* **Encrypted profiles**: each user’s interests are stored as `euint64` on-chain; plaintext never leaves the browser.
* **Private matching**:

  * **Any overlap**: do two users share at least one interest?
  * **Min overlap**: do they share at least *N* interests? (homomorphic popcount).
* **Per-user decryption (ACL)**: results are decryptable via **`userDecrypt`** for the two participants.
* **FHE‑native access control**: contract uses `FHE.allow`, `FHE.allowThis`, optional `FHE.makePubliclyDecryptable`.
* **Pure frontend**: single‑page app with Zama’s official **Relayer SDK** only (no deprecated libs).

---

## 🧠 How It Works

1. **Client‑side encryption**: the frontend uses `createEncryptedInput(...)` to encrypt a 64‑bit bitmask (interests).
2. **On‑chain storage**: `submitProfile(bytes32 handle, bytes proof)` → `FHE.fromExternal(...)` → stores `euint64` under the caller.
3. **Matching**:

   * `checkAnyOverlap(other)`: `FHE.and(a,b)` then `FHE.gt(..., 0)` → `ebool`.
   * `checkMinOverlap(other, N)`: `FHE.and(a,b)` then homomorphic **popcount** ≥ `N` → `ebool`.
4. **Decryption**: the returned `ebool` handle can be decrypted by both users via **`userDecrypt`** (EIP‑712 signing).

> ⚠️ `euint256`/`eaddress` arithmetic is unsupported in FHEVM. We stick to `euint64` + comparison/bitwise ops.

---

## 📦 Project Structure

```
frontend/
  public/
    index.html        # SPA (Relayer SDK + ethers v6)
contracts/
  PrivateInterestMatcher.sol
```

---

## 🔗 Deployments & Endpoints

* **Contract (Sepolia)**: `0xea8F27a23027dfDDF79E7A354033dA8a0ca906cd`
* **KMS (Sepolia)**: `0x1364cBBf2cDF5032C47d8226a6f6FBD2AFCDacAC`
* **Relayer URL**: `https://relayer.testnet.zama.cloud`
* **Gateway URL**: `https://gateway.sepolia.zama.ai/`

> Update these values in `frontend/public/index.html` if you switch networks.

---

## ⚙️ Installation & Run (Frontend)

Requirements: Node 18+ *or* Python 3, MetaMask with **Sepolia** test ETH.

```bash
# 1) clone your repo
# git clone https://github.com/<you>/<repo>.git
cd <repo>

# 2) serve the static SPA (choose any)
# a) Using Node
npx serve -s frontend/public -l 8080
# b) Using Python
python3 -m http.server 8080 -d frontend/public

# 3) open the app
# http://localhost:8080
```

> If your browser complains about COOP/COEP while serving locally, you can temporarily comment out those `<meta>` tags in the HTML head.

---

## 🚀 Using the dApp

1. **Connect MetaMask** (auto‑switches to Sepolia).
2. **Select interests** → the UI computes a 64‑bit mask.
3. **Submit / Update Profile** → encrypts locally, stores encrypted `euint64` on-chain.
4. **Match**:

   * Enter your partner’s address.
   * Click **Check ANY overlap** (fast) or **Check MIN overlap** (heavier, N=1..64).
5. **Decrypt result** with **`userDecrypt`** (EIP‑712). Only you and your partner have rights to decrypt.

Tips:

* For quick testing, use two accounts and ensure they share at least one interest.
* `MIN overlap` performs a homomorphic popcount; expect higher gas/latency.

---

## 🧩 Smart Contract API (summary)

```solidity
// Profile
function submitProfile(externalEuint64 interestsExt, bytes proof) external;
function hasProfile(address user) external view returns (bool);
function getMyInterestsHandle() external view returns (bytes32);

// Matching
function checkAnyOverlap(address other) external returns (ebool);
function checkMinOverlap(address other, uint8 minCommon) external returns (ebool);

// Stored handles (optional reads)
function getAnyOverlapHandle(address x, address y) external view returns (bytes32);
function getMinOverlapHandle(address x, address y, uint8 minCommon) external view returns (bytes32);
```

Events:

* `ProfileUpdated(address user, bytes32 interestsHandle)`
* `MatchComputedAny(address a, address b, bytes32 resultHandle)`
* `MatchComputedMin(address a, address b, uint8 minCommon, bytes32 resultHandle)`

---

## 🛡️ Security & Privacy Notes

* **No plaintext** leaves the browser; profiles and match results are **FHE‑encrypted** on‑chain.
* Decryption is governed by **FHE ACL** (`FHE.allow`, `FHE.allowThis`).
* Public decryption is **off by default**; enable with `FHE.makePubliclyDecryptable` only when both users consent.
* Avoid FHE ops in `view/pure` functions. Heavy FHE ops (e.g., popcount) cost more gas.

---

## 🧰 Dev: Compile/Deploy (optional)

If you modify the contract:

```bash
# install deps
npm i

# compile
npx hardhat clean && npx hardhat compile

# deploy to Sepolia (example using hardhat-deploy)
#   Ensure your deploy script targets the correct contract name and network
npx hardhat deploy --network sepolia
```

Make sure to use only Zama’s official Solidity lib:

```solidity
import { FHE, euint64, ebool, externalEuint64 } from "@fhevm/solidity/lib/FHE.sol";
import { SepoliaConfig } from "@fhevm/solidity/config/ZamaConfig.sol";
```

---

## 🧪 Test Playbook

* Account **A**: choose interests `[0,1,2]` → Submit.
* Account **B**: choose interests `[2,3]` → Submit.
* **A** checks **ANY** vs **B** → decrypts → **true** (shared #2).
* **A** checks **MIN=2** vs **B** → decrypts → **false**.

---

## 🐛 Troubleshooting

* **MetaMask not found**: install/enable the extension; use `http://localhost:8080` (not `file://`).
* **Wrong network**: the app requests Sepolia (`0xaa36a7`). Accept the switch.
* **KMS not found**: verify `KMS_ADDRESS` for the network.
* **userDecrypt returns empty**: ensure the result handle belongs to your pair and was produced by the contract (only those two addresses have ACL).

---

## 📄 License

MIT — see `LICENSE`.

---

## 🙌 Acknowledgements

Built with ❤️ on **ZAMA FHEVM** using the official **Relayer SDK** and `@fhevm/solidity` libraries.
