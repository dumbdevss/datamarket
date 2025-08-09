// This setup uses Hardhat Ignition to manage smart contract deployments.
// Learn more about it at https://hardhat.org/ignition

const { buildModule } = require("@nomicfoundation/hardhat-ignition/modules");

module.exports = buildModule("DatasetMarketplaceModule", (m) => {
  // Deploy the DatasetMarketplace contract
  // The constructor takes no parameters as it uses msg.sender as the initial owner
  const datasetMarketplace = m.contract("DatasetMarketplace", []);

  return { datasetMarketplace };
});
