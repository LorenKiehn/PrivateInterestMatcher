import { DeployFunction } from "hardhat-deploy/types";
import { HardhatRuntimeEnvironment } from "hardhat/types";

const func: DeployFunction = async (hre: HardhatRuntimeEnvironment) => {
  const { deployments, getNamedAccounts } = hre;
  const { deploy, log, read } = deployments;
  const { deployer } = await getNamedAccounts();

  const res = await deploy("PrivateInterestMatcher", {
    from: deployer,
    // ⬇️ укажи FQN: путь к файлу и имя контракта
    contract: "contracts/PrivateInterestMatcher.sol:PrivateInterestMatcher",
    args: [],
    log: true,
  });

  log(`✅ PrivateInterestMatcher deployed at: ${res.address}`);

  try {
    const v: string = await read("PrivateInterestMatcher", "version");
    log(`ℹ️ version(): ${v}`);
  } catch (e) {
    log(`(warn) version() read failed: ${(e as Error).message}`);
  }
};

export default func;
func.id = "deploy_PrivateInterestMatcher";
func.tags = ["PrivateInterestMatcher"];
