// Lighthouse Fund app settings.
// Leave SUPABASE_URL empty to run in demo mode (data stays in this browser only).
// The key below is the publishable key, which is safe to be public. Never put a secret key here.
window.LIGHTHOUSE_CONFIG = {
  SUPABASE_URL: "https://ubsvtdzwcfyxfpgozmhx.supabase.co",
  SUPABASE_ANON_KEY: "sb_publishable_UGJKCcLuQelrTVuxVBVWrQ_MuEiIqIe",

  // CSV price feed. Columns: code,name,sector,price,change_pct,market_cap,excluded,updated
  PRICES_CSV_URL: "https://docs.google.com/spreadsheets/d/13SfuLb3d5nv2o2-GCNQIRsD1OU-pD1rG4j0TeGA5xNg/gviz/tq?tqx=out:csv&headers=1&sheet=Feed",

  FUND_NAME: "AFSA Lighthouse Fund",
  CHARTER_VERSION: "2026-12", // change this when the charter in js/charter.js changes
  CHARTER_REAGREE: true, // members who agreed to an older version are asked to agree again
  STARTING_CAPITAL: 100000,
  INCEPTION_DATE: "2027-07-01",
  ETF_CODE: "VAS",
  BROKERAGE_FLAT: 0, // trades are free. Set to 10 and 0.001 to charge brokerage again
  BROKERAGE_RATE: 0, // (the database function check_trade must be changed to match)
  ENFORCE_EXCLUSIONS: false, // true blocks stocks flagged "excluded" in the feed (the ten largest)
  COMPANY_INFO_URL: "https://www.marketindex.com.au/asx/{code}", // {code} is replaced in lower case
  MAX_STOCK_WEIGHT: 0.15,
  REVIEW_DROP: 0.07, // a holding down this much from its average cost needs a formal review (charter section 6)
  STOP_LOSS_DROP: 0.12, // a holding down this much is sold unless the committee keeps it (charter section 6)
  MIN_ETF_VALUE: 0, // set to 40000 to bring back the index ETF floor
  ACTIVE_SLEEVE_CAP: 30000,
  SPREAD: 0.001, // market buys fill 0.1% above the quoted price and sells 0.1% below (the database update must match)
  PRICE_REFRESH_SECONDS: 120,

  // Macro desk. Prices come from the feed sheet's Macro tab (columns code,name,price,change_pct,updated).
  MACRO_CSV_URL: "https://docs.google.com/spreadsheets/d/13SfuLb3d5nv2o2-GCNQIRsD1OU-pD1rG4j0TeGA5xNg/gviz/tq?tqx=out:csv&headers=1&sheet=Macro",
  // Limits as a share of the fund. GROSS is all positions together at face value; MAX_LOSS is the most one position may lose at its stop.
  MACRO_LIMITS: { GROSS: 0.6, MAX_LOSS: 0.01 },
  // feed = the row in the Macro tab that prices it. longMax and shortMax are net limits for that instrument.
  MACRO_INSTRUMENTS: [
    { code: "SPI", feed: "XJO", name: "ASX 200 futures", sub: "S&P/ASX 200 index", longMax: 0.10, shortMax: 0.30, dp: 1, note: "Priced off the S&P/ASX 200 index" },
    { code: "BONDS", feed: "BONDS", name: "Bond futures", sub: "Australian government bonds", longMax: 0.20, shortMax: 0.20, dp: 2, note: "Priced off the Vanguard Australian Government Bond ETF (VGB). Long gains when interest rates fall" },
    { code: "AUDUSD", feed: "AUDUSD", name: "Australian dollar", sub: "AUD/USD", longMax: 0.15, shortMax: 0.15, dp: 4, note: "Long gains when the Australian dollar rises against the US dollar" },
    { code: "GOLD", feed: "GOLD", name: "Gold", sub: "Betashares Gold (QAU)", longMax: 0.10, shortMax: 0, dp: 2, note: "Priced off the Betashares gold ETF (QAU). Long only" }
  ],

  // Home page. A short thesis for a stock the fund holds, shown on its card, for example
  // THESES: { JBH: "Market-leading retailer with strong cash generation." }
  THESES: {},
  // Home page team section, hidden while this is empty, for example
  // TEAM: [{ name: "Alex Smith", role: "Fund Manager" }]
  TEAM: []
};
