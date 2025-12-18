// SPDX-License-Identifier: MIT
pragma solidity 0.7.0;

import "./IERC20.sol";
import "./IMintableToken.sol";
import "./IDividends.sol";
import "./SafeMath.sol";

contract Token is IERC20, IMintableToken, IDividends {
  // ------------------------------------------ //
  // ----- BEGIN: DO NOT EDIT THIS SECTION ---- //
  // ------------------------------------------ //
  using SafeMath for uint256;

  uint256 public totalSupply;
  uint256 public decimals = 18;
  string public name = "Test token";
  string public symbol = "TEST";

  mapping (address => uint256) public balanceOf;
  // ------------------------------------------ //
  // ----- END: DO NOT EDIT THIS SECTION ------ //  
  // ------------------------------------------ //

  // ------------------------------------------------
  // ERC20 state
  // ------------------------------------------------

  mapping(address => mapping(address => uint256)) private _allowances;

  // Standard ERC20 events
  event Transfer(address indexed from, address indexed to, uint256 value);
  event Approval(address indexed owner, address indexed spender, uint256 value);

  // ------------------------------------------------
  // Holders tracking (only non-zero balances)
  // ------------------------------------------------

  address[] private _tokenHolders;                 // list of holders with non-zero balance
  mapping(address => uint256) private _holderIndex; // 1-based index in _tokenHolders, 0 = not present

  // ------------------------------------------------
  // Dividends state
  // ------------------------------------------------

  mapping(address => uint256) private _dividendBalance;

  // =================================================
  // Internal helpers
  // =================================================

  function _addHolder(address holder) internal {
    if (holder == address(0)) {
      return;
    }

    // Only add if not already present and now has non-zero balance
    if (_holderIndex[holder] == 0 && balanceOf[holder] > 0) {
      _tokenHolders.push(holder);
      _holderIndex[holder] = _tokenHolders.length; // 1-based indexing
    }
  }

  function _removeHolder(address holder) internal {
    if (holder == address(0)) {
      return;
    }

    // Only remove if present and balance is zero
    uint256 index = _holderIndex[holder];
    if (index == 0 || balanceOf[holder] != 0) {
      return;
    }

    uint256 lastIndex = _tokenHolders.length;
    if (lastIndex == 0) {
      return;
    }

    if (index != lastIndex) {
      // Swap with last
      address lastHolder = _tokenHolders[lastIndex - 1];
      _tokenHolders[index - 1] = lastHolder;
      _holderIndex[lastHolder] = index;
    }

    _tokenHolders.pop();
    _holderIndex[holder] = 0;
  }

  function _updateHoldersOnBalanceChange(address holder) internal {
    if (balanceOf[holder] == 0) {
      _removeHolder(holder);
    } else {
      _addHolder(holder);
    }
  }

  // =================================================
  // IERC20
  // =================================================

  function allowance(address owner, address spender) external view override returns (uint256) {
    return _allowances[owner][spender];
  }

  function transfer(address to, uint256 value) external override returns (bool) {
    require(to != address(0), "Token: transfer to the zero address");
    require(balanceOf[msg.sender] >= value, "Token: transfer amount exceeds balance");

    balanceOf[msg.sender] = balanceOf[msg.sender].sub(value);
    balanceOf[to] = balanceOf[to].add(value);

    _updateHoldersOnBalanceChange(msg.sender);
    _updateHoldersOnBalanceChange(to);

    emit Transfer(msg.sender, to, value);
    return true;
  }

  function approve(address spender, uint256 value) external override returns (bool) {
    require(spender != address(0), "Token: approve to the zero address");

    _allowances[msg.sender][spender] = value;
    emit Approval(msg.sender, spender, value);
    return true;
  }

  function transferFrom(address from, address to, uint256 value) external override returns (bool) {
    require(to != address(0), "Token: transfer to the zero address");
    require(balanceOf[from] >= value, "Token: transfer amount exceeds balance");
    require(_allowances[from][msg.sender] >= value, "Token: transfer amount exceeds allowance");

    _allowances[from][msg.sender] = _allowances[from][msg.sender].sub(value);

    balanceOf[from] = balanceOf[from].sub(value);
    balanceOf[to] = balanceOf[to].add(value);

    _updateHoldersOnBalanceChange(from);
    _updateHoldersOnBalanceChange(to);

    emit Transfer(from, to, value);
    return true;
  }

  // =================================================
  // IMintableToken
  // =================================================

  /**
   * Deposit ETH and mint equal number of tokens to caller.
   */
  function mint() external payable override {
    require(msg.value > 0, "Token: must send ETH to mint");

    uint256 amount = msg.value;

    totalSupply = totalSupply.add(amount);
    balanceOf[msg.sender] = balanceOf[msg.sender].add(amount);

    _updateHoldersOnBalanceChange(msg.sender);

    emit Transfer(address(0), msg.sender, amount);
  }

  /**
   * Burn caller's entire token balance and send equivalent ETH to dest.
   */
  function burn(address payable dest) external override {
    require(dest != address(0), "Token: burn to the zero address");

    uint256 amount = balanceOf[msg.sender];
    require(amount > 0, "Token: nothing to burn");

    balanceOf[msg.sender] = 0;
    totalSupply = totalSupply.sub(amount);

    _updateHoldersOnBalanceChange(msg.sender);

    emit Transfer(msg.sender, address(0), amount);

    dest.transfer(amount);
  }

  // =================================================
  // IDividends
  // =================================================

  /**
   * Get the number of token holders with non-zero balance.
   */
  function getNumTokenHolders() external view override returns (uint256) {
    return _tokenHolders.length;
  }

  /**
   * Get the address at the given 1-based index.
   */
  function getTokenHolder(uint256 index) external view override returns (address) {
    if (index == 0 || index > _tokenHolders.length) {
      return address(0);
    }
    return _tokenHolders[index - 1];
  }

  /**
   * Record a dividend and assign shares to all current holders according to
   * their proportion of the total supply at this moment.
   */
  function recordDividend() external payable override {
    require(msg.value > 0, "Token: no ETH supplied for dividend");
    require(totalSupply > 0, "Token: no tokens in supply");

    uint256 numHolders = _tokenHolders.length;
    for (uint256 i = 0; i < numHolders; i++) {
      address holder = _tokenHolders[i];
      uint256 balance = balanceOf[holder];
      if (balance == 0) {
        continue;
      }
      uint256 share = msg.value.mul(balance).div(totalSupply);
      if (share > 0) {
        _dividendBalance[holder] = _dividendBalance[holder].add(share);
      }
    }
    // Any remainder from integer division stays in the contract.
  }

  function getWithdrawableDividend(address payee) external view override returns (uint256) {
    return _dividendBalance[payee];
  }

  function withdrawDividend(address payable dest) external override {
    require(dest != address(0), "Token: withdraw to the zero address");

    uint256 amount = _dividendBalance[msg.sender];
    require(amount > 0, "Token: no dividend to withdraw");

    _dividendBalance[msg.sender] = 0;
    dest.transfer(amount);
  }
}
