// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title DatasetMarketplace
 * @dev A comprehensive marketplace for datasets with auction functionality
 */
contract DatasetMarketplace is ReentrancyGuard, Ownable {
    // Simple counters
    uint256 private _datasetIds;
    uint256 private _auctionIds;
    uint256 private _transactionIds;
    
    // Fee configuration
    uint256 public constant TRANSACTION_FEE_PERCENT = 50; // 0.5% = 50 basis points
    uint256 public constant BASIS_POINTS = 10000; // 100% = 10000 basis points
    uint256 public collectedFees;
    
    // Dataset structure
    struct Dataset {
        uint256 id;
        string pieceCID;
        string payloadCID;
        string fileLink;
        string thumbnail;
        uint256 fileSize; // in bytes
        string name;
        string description;
        string category;
        address owner;
        uint256 price;
        bool isForSale;
        bool isActive;
        bool isAuction;
        uint256 uploadTimestamp;
        string[] tags;
        uint256 downloadCount;
        Transaction[] transactionHistory;
        uint256[] auctionHistory; // Array of auction IDs for this dataset
        uint256 currentAuctionId; // Current active auction ID (0 if none)
    }
    
    // Auction structure
    struct Auction {
        uint256 id;
        uint256 datasetId;
        address seller;
        uint256 startingPrice;
        uint256 currentBid;
        address currentBidder;
        uint256 startTime;
        uint256 endTime;
        bool isActive;
        bool isCompleted;
        Bid[] bids;
    }
    
    // Bid structure
    struct Bid {
        address bidder;
        uint256 amount;
        uint256 timestamp;
    }
    
    // Transaction history structure
    struct Transaction {
        uint256 id;
        address buyer;
        address seller;
        uint256 amount;
        uint256 timestamp;
        TransactionType transactionType;
    }
    
    enum TransactionType {
        DirectPurchase,
        AuctionSale
    }
    
    // Mappings
    mapping(uint256 => Dataset) public datasets;
    mapping(uint256 => Auction) public auctions;
    mapping(uint256 => Bid[]) public auctionBids;
    mapping(address => uint256[]) public userDatasets;
    mapping(address => uint256[]) public userPurchases;
    mapping(address => mapping(uint256 => bool)) public hasAccess;
    
    // Events
    event DatasetUploaded(
        uint256 indexed datasetId,
        address indexed owner,
        string name,
        uint256 price,
        string category,
        uint256 fileSize
    );
    
    event DatasetPurchased(
        uint256 indexed datasetId,
        address indexed buyer,
        address indexed seller,
        uint256 amount,
        uint256 fee
    );
    
    event AuctionCreated(
        uint256 indexed auctionId,
        uint256 indexed datasetId,
        address indexed seller,
        uint256 startingPrice,
        uint256 endTime
    );
    
    event BidPlaced(
        uint256 indexed auctionId,
        address indexed bidder,
        uint256 amount,
        uint256 fee
    );
    
    event AuctionCompleted(
        uint256 indexed auctionId,
        uint256 indexed datasetId,
        address indexed winner,
        uint256 winningBid
    );
    
    event DatasetDelisted(
        uint256 indexed datasetId,
        address indexed owner
    );
    
    event OwnershipTransferred(
        uint256 indexed datasetId,
        address indexed previousOwner,
        address indexed newOwner
    );
    
    // Modifiers
    modifier onlyDatasetOwner(uint256 _datasetId) {
        require(datasets[_datasetId].owner == msg.sender, "Not dataset owner");
        _;
    }
    
    modifier datasetExists(uint256 _datasetId) {
        require(datasets[_datasetId].isActive, "Dataset does not exist");
        _;
    }
    
    modifier auctionExists(uint256 _auctionId) {
        require(auctions[_auctionId].isActive, "Auction does not exist");
        _;
    }
    
    constructor() Ownable(msg.sender) {}
    
    /**
     * @dev Calculate transaction fee for a given amount
     */
    function calculateFee(uint256 _amount) public pure returns (uint256) {
        return (_amount * TRANSACTION_FEE_PERCENT) / BASIS_POINTS;
    }
    
    /**
     * @dev Calculate total amount including fee
     */
    function calculateTotalWithFee(uint256 _amount) public pure returns (uint256) {
        return _amount + calculateFee(_amount);
    }
    
    /**
     * @dev Upload a new dataset with tag validation
     */
    function uploadDataset(
        string memory _fileLink,
        string memory _thumbnail,
        uint256 _fileSize,
        string memory _name,
        string memory _description,
        string memory _category,
        uint256 _price,
        string[] memory _tags,
        string memory _payloadCID,
        string memory _pieceCID
    ) external returns (uint256) {
        require(bytes(_fileLink).length > 0, "File link cannot be empty");
        require(bytes(_name).length > 0, "Name cannot be empty");
        require(_fileSize > 0, "File size must be greater than 0");
        require(_tags.length > 0, "At least one tag required");
        
        // Validate tags
        for (uint256 i = 0; i < _tags.length; i++) {
            require(bytes(_tags[i]).length > 0, "Empty tag not allowed");
        }
        
        _datasetIds++;
        uint256 newDatasetId = _datasetIds;
        
        Dataset storage newDataset = datasets[newDatasetId];
        newDataset.id = newDatasetId;
        newDataset.fileLink = _fileLink;
        newDataset.thumbnail = _thumbnail;
        newDataset.fileSize = _fileSize;
        newDataset.name = _name;
        newDataset.description = _description;
        newDataset.category = _category;
        newDataset.owner = msg.sender;
        newDataset.price = _price;
        newDataset.isForSale = _price > 0;
        newDataset.isActive = true;
        newDataset.isAuction = false;
        newDataset.uploadTimestamp = block.timestamp;
        newDataset.tags = _tags;
        newDataset.downloadCount = 0;
        newDataset.payloadCID = _payloadCID;
        newDataset.pieceCID = _pieceCID;
        
        userDatasets[msg.sender].push(newDatasetId);
        hasAccess[msg.sender][newDatasetId] = true;
        
        emit DatasetUploaded(newDatasetId, msg.sender, _name, _price, _category, _fileSize);
        
        return newDatasetId;
    }
    
    /**
     * @dev Purchase a dataset directly (includes 0.5% transaction fee)
     */
    function purchaseDataset(uint256 _datasetId) 
        external 
        payable 
        nonReentrant 
        datasetExists(_datasetId) 
    {
        Dataset storage dataset = datasets[_datasetId];
        require(dataset.isForSale, "Dataset is not for sale");
        require(dataset.owner != msg.sender, "Cannot purchase own dataset");
        require(!hasAccess[msg.sender][_datasetId], "Already have access");
        
        address seller = dataset.owner;
        uint256 datasetPrice = dataset.price;
        uint256 fee = calculateFee(datasetPrice);
        uint256 totalRequired = calculateTotalWithFee(datasetPrice);
        
        require(msg.value >= totalRequired, "Insufficient payment including fee");
        
        // Grant access to buyer
        hasAccess[msg.sender][_datasetId] = true;
        userPurchases[msg.sender].push(_datasetId);
        
        // Increment download count
        dataset.downloadCount++;
        
        // Collect fee
        collectedFees += fee;
        
        // Record transaction
        _recordTransaction(_datasetId, msg.sender, seller, datasetPrice, TransactionType.DirectPurchase);
        
        // Transfer payment to seller
        (bool success, ) = payable(seller).call{value: datasetPrice}("");
        require(success, "Payment transfer failed");
        
        // Refund excess payment
        if (msg.value > totalRequired) {
            (bool refundSuccess, ) = payable(msg.sender).call{value: msg.value - totalRequired}("");
            require(refundSuccess, "Refund failed");
        }
        
        emit DatasetPurchased(_datasetId, msg.sender, seller, datasetPrice, fee);
    }
    
    /**
     * @dev Create an auction for a dataset
     */
    function createAuction(
        uint256 _datasetId,
        uint256 _startingPrice,
        uint256 _duration
    ) external onlyDatasetOwner(_datasetId) datasetExists(_datasetId) returns (uint256) {
        require(_duration > 0, "Duration must be greater than 0");
        require(_startingPrice > 0, "Starting price must be greater than 0");
        require(!datasets[_datasetId].isAuction, "Dataset already in auction");
        
        _auctionIds++;
        uint256 newAuctionId = _auctionIds;
        
        Auction storage newAuction = auctions[newAuctionId];
        newAuction.id = newAuctionId;
        newAuction.datasetId = _datasetId;
        newAuction.seller = msg.sender;
        newAuction.startingPrice = _startingPrice;
        newAuction.currentBid = 0;
        newAuction.currentBidder = address(0);
        newAuction.startTime = block.timestamp;
        newAuction.endTime = block.timestamp + _duration;
        newAuction.isActive = true;
        newAuction.isCompleted = false;
        
        // Remove from direct sale and set auction status
        datasets[_datasetId].isForSale = false;
        datasets[_datasetId].isAuction = true;
        datasets[_datasetId].currentAuctionId = newAuctionId;
        datasets[_datasetId].auctionHistory.push(newAuctionId);
        
        emit AuctionCreated(newAuctionId, _datasetId, msg.sender, _startingPrice, newAuction.endTime);
        
        return newAuctionId;
    }
    
    /**
     * @dev Place a bid on an auction
     */
    function placeBid(uint256 _auctionId) 
        external 
        payable 
        nonReentrant 
        auctionExists(_auctionId) 
    {
        Auction storage auction = auctions[_auctionId];
        require(block.timestamp < auction.endTime, "Auction has ended");
        require(msg.sender != auction.seller, "Seller cannot bid on own auction");
        
        uint256 bidAmountWithFee = msg.value;
        uint256 bidAmount = (bidAmountWithFee * BASIS_POINTS) / (BASIS_POINTS + TRANSACTION_FEE_PERCENT);
        uint256 fee = bidAmountWithFee - bidAmount;
        
        require(bidAmount > auction.currentBid, "Bid must be higher than current bid");
        require(bidAmount >= auction.startingPrice, "Bid must be at least starting price");
        
        // Refund previous bidder
        if (auction.currentBidder != address(0)) {
            uint256 previousBidAmount = auction.currentBid;
            uint256 previousFee = calculateFee(previousBidAmount);
            uint256 previousTotal = calculateTotalWithFee(previousBidAmount);
            
            collectedFees -= previousFee;
            
            (bool success, ) = payable(auction.currentBidder).call{value: previousTotal}("");
            require(success, "Refund to previous bidder failed");
        }
        
        // Collect fee for new bid
        collectedFees += fee;
        
        // Update auction
        auction.currentBid = bidAmount;
        auction.currentBidder = msg.sender;
        
        // Record bid
        auctionBids[_auctionId].push(Bid({
            bidder: msg.sender,
            amount: bidAmount,
            timestamp: block.timestamp
        }));
        
        emit BidPlaced(_auctionId, msg.sender, bidAmount, fee);
    }
    
    /**
     * @dev Complete an auction
     */
    function completeAuction(uint256 _auctionId) 
        external 
        nonReentrant 
        auctionExists(_auctionId) 
    {
        Auction storage auction = auctions[_auctionId];
        require(block.timestamp >= auction.endTime, "Auction has not ended yet");
        require(!auction.isCompleted, "Auction already completed");
        require(datasets[auction.datasetId].owner == msg.sender, "Only dataset owner can complete auction");
        
        auction.isCompleted = true;
        auction.isActive = false;
        
        datasets[auction.datasetId].isAuction = false;
        datasets[auction.datasetId].currentAuctionId = 0; // Clear current auction
        
        if (auction.currentBidder != address(0)) {
            address previousOwner = datasets[auction.datasetId].owner;
            address newOwner = auction.currentBidder;
            
            // Update ownership and access
            datasets[auction.datasetId].owner = newOwner;
            hasAccess[newOwner][auction.datasetId] = true;
            hasAccess[previousOwner][auction.datasetId] = false;
            userPurchases[newOwner].push(auction.datasetId);
            
            // Update user datasets
            userDatasets[newOwner].push(auction.datasetId);
            _removeFromUserDatasets(previousOwner, auction.datasetId);
            
            emit OwnershipTransferred(auction.datasetId, previousOwner, newOwner);
            
            datasets[auction.datasetId].downloadCount++;
            
            // Record transaction
            _recordTransaction(
                auction.datasetId, 
                newOwner, 
                previousOwner, 
                auction.currentBid, 
                TransactionType.AuctionSale
            );
            
            // Transfer payment to seller
            (bool success, ) = payable(auction.seller).call{value: auction.currentBid}("");
            require(success, "Payment transfer failed");
            
            emit AuctionCompleted(_auctionId, auction.datasetId, newOwner, auction.currentBid);
        } else {
            datasets[auction.datasetId].isForSale = true;
        }
    }
    
    /**
     * @dev Get all datasets
     */
    function getAllDatasets() external view returns (Dataset[] memory) {
        uint256 totalDatasets = _datasetIds;
        uint256 activeCount = 0;
        
        for (uint256 i = 1; i <= totalDatasets; i++) {
            if (datasets[i].isActive) {
                activeCount++;
            }
        }
        
        Dataset[] memory activeDatasets = new Dataset[](activeCount);
        uint256 currentIndex = 0;
        
        for (uint256 i = 1; i <= totalDatasets; i++) {
            if (datasets[i].isActive) {
                activeDatasets[currentIndex] = datasets[i];
                currentIndex++;
            }
        }
        
        return activeDatasets;
    }
    
    /**
     * @dev Get datasets by wallet address
     */
    function getDatasetsByWallet(address _wallet) external view returns (Dataset[] memory) {
        uint256[] memory datasetIds = userDatasets[_wallet];
        Dataset[] memory walletDatasets = new Dataset[](datasetIds.length);
        
        for (uint256 i = 0; i < datasetIds.length; i++) {
            walletDatasets[i] = datasets[datasetIds[i]];
        }
        
        return walletDatasets;
    }
    
    /**
     * @dev Get purchased datasets by wallet
     */
    function getPurchasedDatasets(address _wallet) external view returns (Dataset[] memory) {
        uint256[] memory purchasedIds = userPurchases[_wallet];
        Dataset[] memory purchasedDatasets = new Dataset[](purchasedIds.length);
        
        for (uint256 i = 0; i < purchasedIds.length; i++) {
            purchasedDatasets[i] = datasets[purchasedIds[i]];
        }
        
        return purchasedDatasets;
    }
    
    /**
     * @dev Get transaction history for a dataset
     */
    function getDatasetTransactionHistory(uint256 _datasetId) 
        external 
        view 
        datasetExists(_datasetId)
        returns (Transaction[] memory) 
    {
        return datasets[_datasetId].transactionHistory;
    }
    
    /**
     * @dev Get all transactions for a user
     */
    function getUserTransactionHistory(address _user) 
        external 
        view 
        returns (Transaction[] memory) 
    {
        uint256 totalDatasets = _datasetIds;
        uint256 userTransactionCount = 0;
        
        for (uint256 i = 1; i <= totalDatasets; i++) {
            if (datasets[i].isActive) {
                Transaction[] memory datasetTransactions = datasets[i].transactionHistory;
                for (uint256 j = 0; j < datasetTransactions.length; j++) {
                    if (datasetTransactions[j].buyer == _user || datasetTransactions[j].seller == _user) {
                        userTransactionCount++;
                    }
                }
            }
        }
        
        Transaction[] memory userTransactions = new Transaction[](userTransactionCount);
        uint256 currentIndex = 0;
        
        for (uint256 i = 1; i <= totalDatasets; i++) {
            if (datasets[i].isActive) {
                Transaction[] memory datasetTransactions = datasets[i].transactionHistory;
                for (uint256 j = 0; j < datasetTransactions.length; j++) {
                    if (datasetTransactions[j].buyer == _user || datasetTransactions[j].seller == _user) {
                        userTransactions[currentIndex] = datasetTransactions[j];
                        currentIndex++;
                    }
                }
            }
        }
        
        return userTransactions;
    }
    
    /**
     * @dev Get active auctions
     */
    function getActiveAuctions() external view returns (Auction[] memory) {
        uint256 totalAuctions = _auctionIds;
        uint256 activeCount = 0;
        
        for (uint256 i = 1; i <= totalAuctions; i++) {
            if (auctions[i].isActive && block.timestamp < auctions[i].endTime) {
                activeCount++;
            }
        }
        
        Auction[] memory activeAuctions = new Auction[](activeCount);
        uint256 currentIndex = 0;
        
        for (uint256 i = 1; i <= totalAuctions; i++) {
            if (auctions[i].isActive && block.timestamp < auctions[i].endTime) {
                activeAuctions[currentIndex] = auctions[i];
                currentIndex++;
            }
        }
        
        return activeAuctions;
    }
    
    /**
     * @dev Get bids for an auction
     */
    function getAuctionBids(uint256 _auctionId) external view returns (Bid[] memory) {
        return auctionBids[_auctionId];
    }
    
    /**
     * @dev Get auction history for a dataset
     */
    function getDatasetAuctionHistory(uint256 _datasetId) 
        external 
        view 
        datasetExists(_datasetId)
        returns (Auction[] memory) 
    {
        uint256[] memory auctionIds = datasets[_datasetId].auctionHistory;
        Auction[] memory datasetAuctions = new Auction[](auctionIds.length);
        
        for (uint256 i = 0; i < auctionIds.length; i++) {
            datasetAuctions[i] = auctions[auctionIds[i]];
        }
        
        return datasetAuctions;
    }
    
    /**
     * @dev Get current active auction for a dataset
     */
    function getCurrentAuction(uint256 _datasetId) 
        external 
        view 
        datasetExists(_datasetId)
        returns (Auction memory) 
    {
        require(datasets[_datasetId].isAuction, "Dataset is not currently in auction");
        require(datasets[_datasetId].currentAuctionId != 0, "No active auction");
        
        return auctions[datasets[_datasetId].currentAuctionId];
    }
    
    /**
     * @dev Check if user has access to dataset
     */
    function checkAccess(address _user, uint256 _datasetId) external view returns (bool) {
        return hasAccess[_user][_datasetId];
    }
    
    /**
     * @dev Update dataset price (only owner)
     */
    function updateDatasetPrice(uint256 _datasetId, uint256 _newPrice) 
        external 
        onlyDatasetOwner(_datasetId) 
        datasetExists(_datasetId) 
    {
        require(!datasets[_datasetId].isAuction, "Cannot update price during auction");
        datasets[_datasetId].price = _newPrice;
        datasets[_datasetId].isForSale = _newPrice > 0;
    }
    
    /**
     * @dev Toggle dataset sale status (only owner)
     */
    function toggleDatasetSale(uint256 _datasetId) 
        external 
        onlyDatasetOwner(_datasetId) 
        datasetExists(_datasetId) 
    {
        require(!datasets[_datasetId].isAuction, "Cannot toggle sale during auction");
        datasets[_datasetId].isForSale = !datasets[_datasetId].isForSale;
    }
    
    /**
     * @dev Delist a dataset from the marketplace (only owner)
     */
    function delistDataset(uint256 _datasetId) 
        external 
        onlyDatasetOwner(_datasetId) 
        datasetExists(_datasetId) 
    {
        Dataset storage dataset = datasets[_datasetId];
        require(!dataset.isAuction, "Cannot delist dataset that is currently being auctioned");
        
        dataset.isActive = false;
        dataset.isForSale = false;
        
        emit DatasetDelisted(_datasetId, msg.sender);
    }
    
    /**
     * @dev Optimized internal helper function to remove dataset from user's dataset list
     */
    function _removeFromUserDatasets(address _user, uint256 _datasetId) internal {
        uint256[] storage userDatasetList = userDatasets[_user];
        for (uint256 i = 0; i < userDatasetList.length; i++) {
            if (userDatasetList[i] == _datasetId) {
                if (i < userDatasetList.length - 1) {
                    userDatasetList[i] = userDatasetList[userDatasetList.length - 1];
                }
                userDatasetList.pop();
                break;
            }
        }
    }
    
    /**
     * @dev Internal function to record transactions
     */
    function _recordTransaction(
        uint256 _datasetId,
        address _buyer,
        address _seller,
        uint256 _amount,
        TransactionType _type
    ) internal {
        _transactionIds++;
        uint256 newTransactionId = _transactionIds;
        
        Transaction memory newTransaction = Transaction({
            id: newTransactionId,
            buyer: _buyer,
            seller: _seller,
            amount: _amount,
            timestamp: block.timestamp,
            transactionType: _type
        });
        
        datasets[_datasetId].transactionHistory.push(newTransaction);
    }
    
    /**
     * @dev Get contract statistics
     */
    function getContractStats() external view returns (
        uint256 totalDatasets,
        uint256 totalAuctions,
        uint256 totalTransactions,
        uint256 activeAuctions
    ) {
        totalDatasets = _datasetIds;
        totalAuctions = _auctionIds;
        totalTransactions = _transactionIds;
        
        for (uint256 i = 1; i <= totalAuctions; i++) {
            if (auctions[i].isActive && block.timestamp < auctions[i].endTime) {
                activeAuctions++;
            }
        }
    }
    
    /**
     * @dev Withdraw collected transaction fees (only owner)
     */
    function withdrawFees() external onlyOwner {
        require(collectedFees > 0, "No fees to withdraw");
        
        uint256 feesToWithdraw = collectedFees;
        collectedFees = 0;
        
        (bool success, ) = payable(owner()).call{value: feesToWithdraw}("");
        require(success, "Fee withdrawal failed");
    }
    
    /**
     * @dev Get collected fees amount
     */
    function getCollectedFees() external view returns (uint256) {
        return collectedFees;
    }
    
    /**
     * @dev Emergency withdraw function (only owner)
     */
    function emergencyWithdraw() external onlyOwner {
        uint256 balance = address(this).balance;
        require(balance > 0, "No balance to withdraw");
        
        collectedFees = 0;
        
        (bool success, ) = payable(owner()).call{value: balance}("");
        require(success, "Withdrawal failed");
    }
}