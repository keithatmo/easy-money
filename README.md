<div align="center">
  <img src="assets/resources/appIcon.png" alt="EasyMoney icon" width="100" height="100">

  <h1>EasyMoney</h1>

  <p>
    A personal finance tracker built for the Surinamese financial system, where every bank and exchange office applies its own exchange rate.
    <br />
    A fork of <a href="https://github.com/enrique-lozano/Monekin">Monekin</a>. Offline-first, no ads, no tracking.
  </p>
</div>

## Contents

- [Why this fork](#why-this-fork)
- [What is different from Monekin](#what-is-different-from-monekin)
- [How the exchange rates work](#how-the-exchange-rates-work)
- [Features inherited from Monekin](#features-inherited-from-monekin)
- [Tech stack](#tech-stack)
- [Run the code locally](#run-the-code-locally)
- [Status](#status)
- [Credits and license](#credits-and-license)

## Why this fork

Most finance apps assume that one currency pair has one exchange rate. In Suriname that is not the case. The central bank (CBvS) publishes a reference rate, and every bank and exchange office applies its own buying and selling rate on top of it. Moving money between your own accounts therefore costs a different amount depending on where the account is held and who does the conversion.

Monekin keeps a single rate per currency, which cannot describe that. EasyMoney adds the missing piece: the financial institution, with the rates it really applies.

## What is different from Monekin

- **Financial institutions.** Create the banks and exchange offices you use and link each of your accounts to one. An institution does not need to own any account, so an exchange office can exist only for its rates.
- **Buy and sell rates per institution.** For each currency an institution has a buy rate and a sell rate, per day, expressed in your preferred currency (SRD).
- **Transfers use the institution's rate.** A transfer between two of your accounts in different currencies starts from the rate of the institution that holds the origin account. You can pick another institution or type the rate you were given. Without a rate for that institution, it falls back to the central bank rate.
- **Register and compare in the currency manager.** The exchange rate form of the currency manager has a source: the market rate, or one of your institutions with a buy and a sell rate. While typing, the market rate of that day and the margin over it are shown. The details of a currency list the latest rates of every institution next to the market rate.
- **Rates are remembered.** After a new transfer, the rate it used is kept as that day's quote of the institution, so you never have to maintain a rate list. A rate that only fell back to the central bank rate is never stored as the institution's.
- **Transfer details compare the rates.** A transfer shows the financial institution whose rate it used, the rate it got, the central bank rate of that day and the difference in amount and percentage.
- **Reporting is unchanged.** Balances, net worth and statistics keep using the central bank rates you maintain under the currencies settings. Only transfers between your own accounts use institution rates.

## How the exchange rates work

Every institution rate is the price of 1 unit of a currency in your preferred currency. Taking SRD as the preferred currency and a bank that buys USD at 38 and sells it at 39:

| Transfer | Rate used | Why |
| --- | --- | --- |
| USD to SRD | 38 | You sell USD to the bank, so its buy rate applies |
| SRD to USD | 1 / 39 | You buy USD from the bank, so its sell rate applies |
| USD to EUR | buy(USD) / sell(EUR) | The conversion goes through SRD |

Moving money out and back in always loses the spread, which is exactly the cost the app makes visible.

## Features inherited from Monekin

- Unlimited accounts and transactions, with recurring transactions
- Net worth, assets, debts and investment tracking (by trade or by snapshot)
- Budgets and goals
- Statistics, charts and a financial health score
- Custom categories, tags and icons
- Many currencies, with exchange rates you maintain yourself
- Local backups and CSV import and export
- Works fully offline

## Tech stack

Flutter with a local SQLite database through [drift](https://github.com/simolus3/drift). All your data stays on your device. The only network use is for securities: searches and prices come from Yahoo Finance, and logos of securities with a ticker symbol from Financial Modeling Prep. See the [Privacy Policy](docs/PRIVACY_POLICY.md).

## Run the code locally

See [docs/RUN_THE_CODE_LOCALLY.md](docs/RUN_THE_CODE_LOCALLY.md). The project guidelines are in [docs/CODE_CONTRIBUTING.md](docs/CODE_CONTRIBUTING.md).

## Status

EasyMoney is a personal project. It is not published in any app store.

| | |
| --- | --- |
| Android application ID | `com.easymoney.easymoney` |
| Database schema | version 16 |
| Languages | English, with the other Monekin languages falling back to English for the new texts |

## Credits and license

EasyMoney is a fork of [Monekin](https://github.com/enrique-lozano/Monekin) by Enrique Lozano and its contributors, and is released under the same [GNU Affero General Public License v3.0](LICENSE). The original copyright notices are kept. The internal Dart package is still called `monekin` to stay close to the original code.
