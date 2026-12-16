# Economy simulator report (M4)

Rules: the game's own World / Trade / Market / Voyage code. Round trips A -> B -> A from a fresh world, start gold 1000G,
8 s of trading per port visit, greedy cargo planner that skips units under a 15 % expected margin, no AI traders (M5).
Voyage cost: 1.25 G per crew and 2.50 G of supplies per ship per sea day.
First = first round trip from a fresh start; repeat = average of the next 6 on the same world (stocks recover only
by game time). pm = G per minute of play. per 1000G = profit per 1000G of working capital (the largest drop of
gold below the trip's starting balance).

## 중국 (명) (start 광저우)

### sloop
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| naha > guangzhou | 425 | 490.3 | 462 | 636 | 722.8 | 300 | 53 |
| ningbo > busan | 634 | 893.5 | 667 | 474 | 666.3 | 301 | 43 |
| guangzhou > naha | 418 | 480.8 | 449 | 585 | 666.1 | 292 | 53 |
| busan > ningbo | 615 | 867.1 | 678 | 456 | 642.1 | 307 | 43 |
| busan > shanghai | 601 | 870.0 | 632 | 445 | 641.7 | 302 | 42 |
| shanghai > busan | 683 | 990.5 | 715 | 435 | 626.7 | 292 | 42 |
| naha > macau | 372 | 440.3 | 406 | 434 | 509.9 | 246 | 51 |
| macau > naha | 257 | 304.1 | 286 | 410 | 481.6 | 250 | 51 |
| ningbo > naha | 398 | 587.2 | 427 | 286 | 420.6 | 247 | 41 |
| naha > ningbo | 490 | 723.3 | 572 | 276 | 406.1 | 234 | 41 |

### caravel (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| guangzhou > naha | 1288 | 1398.4 | 355 | 471 | 516.1 | 213 | 55 |
| naha > guangzhou | 1661 | 1799.6 | 395 | 469 | 513.6 | 204 | 55 |
| ningbo > busan | 1274 | 1727.8 | 453 | 341 | 464.1 | 217 | 44 |
| busan > ningbo | 1224 | 1660.7 | 447 | 319 | 433.8 | 218 | 44 |
| busan > shanghai | 1169 | 1625.2 | 423 | 305 | 427.6 | 208 | 43 |
| naha > macau | 994 | 1118.8 | 310 | 352 | 398.0 | 173 | 53 |
| shanghai > busan | 1482 | 2057.0 | 469 | 277 | 387.9 | 188 | 43 |
| macau > naha | 663 | 747.3 | 251 | 335 | 378.4 | 178 | 53 |
| ningbo > xiamen | 596 | 787.3 | 354 | 222 | 294.9 | 231 | 45 |
| xiamen > ningbo | 650 | 858.9 | 454 | 212 | 282.3 | 206 | 45 |

### junk (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| guangzhou > naha | 1210 | 1299.0 | 330 | 416 | 447.8 | 178 | 56 |
| naha > guangzhou | 1583 | 1697.9 | 370 | 399 | 429.9 | 164 | 56 |
| busan > ningbo | 1166 | 1557.5 | 422 | 289 | 385.9 | 188 | 45 |
| ningbo > busan | 1216 | 1623.6 | 424 | 288 | 385.5 | 177 | 45 |
| busan > shanghai | 1115 | 1531.4 | 399 | 254 | 350.3 | 168 | 44 |
| shanghai > busan | 1428 | 1960.4 | 444 | 240 | 330.7 | 155 | 44 |
| naha > macau | 918 | 1015.5 | 280 | 286 | 317.3 | 136 | 54 |
| macau > naha | 586 | 649.3 | 219 | 281 | 311.8 | 144 | 54 |
| ningbo > xiamen | 537 | 700.3 | 308 | 167 | 217.8 | 164 | 46 |
| xiamen > ningbo | 590 | 770.3 | 404 | 142 | 185.5 | 131 | 46 |

**Two routes with their own reason (§11.4):** PASS. naha > guangzhou is the best repeat route (722.8 G/min); ningbo > busan is 8 % behind (666.3 G/min) but has more first-trip profit per 1000G (667 vs 462).
Same-region top-3 spread of repeat G/min (§5.4 target <= 20 %): east_asia 11 % (722.8 / 666.3 / 641.7)

## 한국 (조선) (start 부산)

### sloop
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| ningbo > busan | 679 | 996.0 | 750 | 517 | 757.5 | 335 | 41 |
| busan > ningbo | 660 | 968.3 | 762 | 509 | 745.3 | 339 | 41 |
| busan > shanghai | 663 | 995.6 | 695 | 490 | 735.5 | 330 | 40 |
| shanghai > busan | 639 | 960.8 | 668 | 489 | 733.8 | 323 | 40 |
| naha > guangzhou | 415 | 503.0 | 442 | 533 | 638.8 | 268 | 50 |
| guangzhou > naha | 363 | 439.6 | 389 | 489 | 586.3 | 263 | 50 |
| naha > macau | 304 | 377.9 | 354 | 350 | 432.9 | 219 | 49 |
| macau > naha | 226 | 280.8 | 252 | 349 | 431.3 | 222 | 49 |
| busan > naha | 556 | 803.9 | 641 | 291 | 420.8 | 295 | 41 |
| naha > busan | 690 | 997.8 | 760 | 277 | 400.0 | 269 | 41 |

### caravel (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| ningbo > busan | 1429 | 2021.5 | 506 | 373 | 529.1 | 239 | 42 |
| busan > ningbo | 1379 | 1950.8 | 501 | 345 | 490.2 | 233 | 42 |
| busan > shanghai | 1317 | 1907.0 | 473 | 333 | 485.5 | 228 | 41 |
| shanghai > busan | 1644 | 2377.6 | 519 | 305 | 445.0 | 207 | 41 |
| naha > guangzhou | 1463 | 1672.7 | 363 | 381 | 440.7 | 182 | 52 |
| guangzhou > naha | 1100 | 1260.5 | 326 | 381 | 440.0 | 190 | 52 |
| naha > macau | 828 | 982.1 | 275 | 243 | 290.0 | 144 | 50 |
| macau > naha | 513 | 609.8 | 214 | 235 | 279.7 | 143 | 50 |
| busan > naha | 767 | 1071.5 | 463 | 199 | 278.5 | 205 | 43 |
| naha > busan | 1054 | 1471.5 | 529 | 184 | 256.9 | 180 | 43 |

### junk (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| ningbo > busan | 1375 | 1916.7 | 478 | 322 | 449.9 | 196 | 43 |
| busan > ningbo | 1325 | 1847.0 | 476 | 305 | 425.5 | 199 | 43 |
| busan > shanghai | 1266 | 1813.4 | 450 | 292 | 419.3 | 193 | 42 |
| shanghai > busan | 1594 | 2281.3 | 495 | 259 | 371.4 | 167 | 42 |
| naha > guangzhou | 1390 | 1573.4 | 339 | 315 | 357.7 | 144 | 53 |
| guangzhou > naha | 1027 | 1163.6 | 302 | 300 | 340.7 | 145 | 53 |
| naha > macau | 757 | 882.9 | 245 | 185 | 216.0 | 99 | 51 |
| busan > naha | 712 | 977.7 | 422 | 151 | 207.2 | 151 | 44 |
| macau > naha | 442 | 516.2 | 182 | 169 | 197.9 | 102 | 51 |
| naha > busan | 999 | 1371.7 | 487 | 140 | 192.6 | 129 | 44 |

**Two routes with their own reason (§11.4):** PASS. ningbo > busan is the best repeat route (757.5 G/min); naha > guangzhou is 16 % behind (638.8 G/min) but has more profit per round trip (533G vs 517G: fewer port visits, more per voyage left running while away).
Same-region top-3 spread of repeat G/min (§5.4 target <= 20 %): east_asia 16 % (757.5 / 735.5 / 638.8)

## 일본 (start 나가사키)

### sloop
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| sakai > kagoshima | 612 | 943.2 | 649 | 465 | 716.5 | 376 | 39 |
| kagoshima > sakai | 723 | 1114.3 | 763 | 463 | 714.1 | 405 | 39 |
| nagasaki > naha | 386 | 579.9 | 405 | 479 | 712.4 | 272 | 40 |
| naha > nagasaki | 448 | 671.3 | 472 | 465 | 691.8 | 265 | 40 |
| hirado > sakai | 512 | 817.9 | 532 | 432 | 690.0 | 336 | 38 |
| nagasaki > kagoshima | 585 | 975.7 | 638 | 411 | 684.9 | 291 | 36 |
| sakai > hirado | 469 | 750.1 | 498 | 422 | 674.2 | 329 | 38 |
| kagoshima > nagasaki | 668 | 1112.5 | 703 | 399 | 664.2 | 278 | 36 |
| nagasaki > hirado | 457 | 761.9 | 506 | 383 | 637.9 | 286 | 36 |
| hirado > nagasaki | 508 | 846.8 | 527 | 367 | 611.4 | 270 | 36 |

### caravel (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| hirado > sakai | 700 | 1087.3 | 361 | 360 | 560.9 | 282 | 39 |
| nagasaki > naha | 925 | 1330.9 | 311 | 377 | 546.4 | 207 | 41 |
| sakai > hirado | 683 | 1060.5 | 343 | 344 | 535.0 | 266 | 39 |
| naha > nagasaki | 1089 | 1564.0 | 348 | 352 | 510.9 | 192 | 41 |
| nagasaki > kagoshima | 937 | 1561.5 | 402 | 303 | 504.3 | 219 | 36 |
| kagoshima > nagasaki | 952 | 1586.9 | 434 | 299 | 498.6 | 211 | 36 |
| nagasaki > hirado | 756 | 1259.4 | 362 | 298 | 496.6 | 224 | 36 |
| kagoshima > sakai | 1452 | 2163.1 | 583 | 328 | 492.7 | 284 | 40 |
| sakai > kagoshima | 1420 | 2113.4 | 540 | 327 | 491.1 | 269 | 40 |
| hirado > nagasaki | 777 | 1295.3 | 374 | 284 | 474.1 | 210 | 36 |

### junk (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| nagasaki > naha | 874 | 1247.0 | 291 | 351 | 502.0 | 187 | 42 |
| hirado > sakai | 654 | 1003.6 | 330 | 322 | 494.5 | 244 | 39 |
| sakai > hirado | 637 | 977.1 | 317 | 318 | 488.2 | 240 | 39 |
| nagasaki > kagoshima | 899 | 1499.1 | 383 | 265 | 441.8 | 189 | 36 |
| kagoshima > nagasaki | 915 | 1524.4 | 410 | 262 | 436.1 | 180 | 36 |
| nagasaki > hirado | 718 | 1196.9 | 341 | 260 | 434.1 | 193 | 36 |
| naha > nagasaki | 1039 | 1480.4 | 326 | 300 | 429.0 | 155 | 42 |
| kagoshima > sakai | 1404 | 2071.2 | 558 | 284 | 420.8 | 238 | 41 |
| sakai > kagoshima | 1372 | 2022.9 | 512 | 283 | 418.9 | 225 | 41 |
| hirado > nagasaki | 740 | 1232.8 | 350 | 247 | 411.6 | 178 | 36 |

**Two routes with their own reason (§11.4):** PASS. sakai > kagoshima is the best repeat route (716.5 G/min); nagasaki > naha is 1 % behind (712.4 G/min) but has more profit per round trip (479G vs 465G: fewer port visits, more per voyage left running while away).
Same-region top-3 spread of repeat G/min (§5.4 target <= 20 %): east_asia 4 % (716.5 / 712.4 / 690.0)

## First round trip on the first route (§5.4 target: 25-40 % of the 1000G start money with the tutorial cargo)
| faction | route | tutorial cargo out / back | tutorial profit | free (greedy) first trip |
|---|---|---|---:|---:|
| ming | guangzhou > xiamen | ginger 20 / tea 10 | 32.4 % (outlay 887G) | 53.5 % |
| joseon | busan > izuhara | transport contract (M3-5) | | |
| japan | nagasaki > hirado | silver 4, lacquerware 2 / raw_silk 2 | 29.4 % (outlay 813G) | 45.7 % |

## Round trips until the gold buys the next ship (§5.4 target 6-10, profit reinvested)
Caravel: the sloop on its best route. Junk: the caravel is bought once the gold also covers 1000G of working capital
and sails as the second fleet (§11.1) on the best caravel route sharing no port with the sloop's; trips are the sloop's,
counted from the caravel's price (a trip under way counts as one, in every column). Sloop alone = the sloop's further
trips, also from the caravel's price, until the gold reaches caravel + junk price without buying (the same wealth).
| faction | sloop route | caravel | caravel route | junk | (bought after) | sloop alone |
|---|---|---:|---|---:|---:|---:|
| ming | naha > guangzhou | **6** (5.3 min) | ningbo > busan | **8** (6.7 min) | 2 | 12 |
| joseon | ningbo > busan | **7** (4.8 min) | naha > guangzhou | **8** (5.5 min) | 3 | 13 |
| japan | sakai > kagoshima | **8** (5.2 min) | nagasaki > naha | **8** (5.2 min) | 3 | 17 |

## v1.0 scope: every sea open (§11.4 M4)
| faction | sea | spread | top 3 repeat G/min |
|---|---|---:|---|
| ming | east_asia | 11 % | naha>guangzhou 723, ningbo>busan 666, busan>shanghai 642 |
| ming | southeast_asia | 13 % | banten>malacca 631, malacca>banda_aceh 625, malacca>ambon 551 |
| ming | indian_ocean | 10 % | bandar_abbas>surat 856, manama>surat 822, surat>hormuz 774 |
| joseon | east_asia | 16 % | ningbo>busan 758, busan>shanghai 735, naha>guangzhou 639 |
| joseon | southeast_asia | 9 % | banda_aceh>malacca 604, banten>malacca 604, malacca>ambon 551 |
| joseon | indian_ocean | 10 % | bandar_abbas>surat 856, manama>surat 822, surat>hormuz 774 |
| japan | east_asia | 4 % | sakai>kagoshima 717, nagasaki>naha 712, hirado>sakai 690 |
| japan | southeast_asia | 9 % | banda_aceh>malacca 604, banten>malacca 604, malacca>ambon 551 |
| japan | indian_ocean | 10 % | bandar_abbas>surat 856, manama>surat 822, surat>hormuz 774 |

One-unit margin per good at target stocks, best free-trade pair of any start faction (target >= 15 %):
| good | margin | faction | buy > sell |
|---|---:|---|---|
| ginseng | 106 % | joseon | busan > ningbo |
| rice | 106 % | ming | kolkata > banda |
| silver | 92 % | japan | nagasaki > manila |
| copper | 78 % | japan | hakata > hoi_an |
| lacquerware | 62 % | japan | nagasaki > hirado |
| raw_silk | 84 % | japan | hoi_an > sakai |
| silk | 101 % | ming | ningbo > goa |
| porcelain | 117 % | ming | guangzhou > goa |
| ginger | 80 % | ming | guangzhou > xiamen |
| tea | 52 % | joseon | xiamen > guangzhou |
| pepper | 108 % | ming | kochi > suez |
| clove | 90 % | ming | ambon > chennai |
| nutmeg | 84 % | ming | banda > suez |
| cinnamon | 101 % | ming | colombo > suez |
| saffron | 64 % | ming | bandar_abbas > surat |
| turmeric | 89 % | ming | chennai > muscat |
| cotton | 104 % | ming | surat > manama |
| carpet | 79 % | ming | hormuz > goa |
| chintz | 100 % | ming | chennai > ambon |
| coffee | 87 % | ming | mocha > suez |
| tin | 76 % | ming | malacca > kolkata |
| gems | 76 % | ming | goa > surat |
| pearls | 87 % | ming | manama > kolkata |
| indigo | 82 % | ming | surat > suez |

## Same-port immediate round trip (§5.2, §11.4)
Every port x good x premium [1000, 500, 700, 200] x game day 0-27; at the target stock quantity 1, 5 and every whole unit, plus
fractional, low and high stocks (target - 0.37, 1.25, 2.5, 1.6 x target + 0.37; 1 unit and the whole stock). Real Market.trade calls: 1371328 cases.
Worst (closest to zero) net: **-0.11G** at kagoshima/rice day 0 premium 200 bp stock 96.37 qty 1 -> PASS (always a loss)

## Normal-stock price gap (§5.4: <= 2.4 no discount, <= 2.6 largest discount)
| good | no discount | 2 % premium |
|---|---:|---:|
| ginseng | 1.98 | 2.13 |
| rice | 1.98 | 2.13 |
| silver | 1.93 | 2.08 |
| copper | 1.74 | 1.87 |
| lacquerware | 1.68 | 1.81 |
| raw_silk | 1.94 | 2.09 |
| silk | 2.03 | 2.19 |
| porcelain | 2.05 | 2.21 |
| ginger | 1.76 | 1.90 |
| tea | 1.47 | 1.58 |
| pepper | 2.05 | 2.21 |
| clove | 1.98 | 2.13 |
| nutmeg | 1.91 | 2.06 |
| cinnamon | 1.91 | 2.06 |
| saffron | 1.62 | 1.75 |
| turmeric | 1.91 | 2.06 |
| cotton | 1.98 | 2.13 |
| carpet | 1.82 | 1.96 |
| chintz | 1.98 | 2.13 |
| coffee | 1.98 | 2.13 |
| tin | 1.82 | 1.96 |
| gems | 1.82 | 1.96 |
| pearls | 1.91 | 2.06 |
| indigo | 1.83 | 1.98 |

## Goods no start faction has a reason to buy (§5.4)
Bought by the planner on some route of some faction: ["ginseng", "rice", "silk", "silver", "porcelain", "ginger", "tea", "copper", "lacquerware", "raw_silk"]. Traded at a market but never bought: **none**. Not placed at any market this stage opens: ["pepper", "clove", "nutmeg", "cinnamon", "saffron", "turmeric", "cotton", "carpet", "chintz", "coffee", "tin", "gems", "pearls", "indigo"].

## Stock shock (every market 30 % off target at the start, as AI traders could leave it)
Favourable: producers 30 % over target, other markets 30 % under. Adverse: the reverse.
- ming naha > guangzhou: first 691G / 425G / 234G (favourable / normal / adverse), repeat 790.3 / 722.8 / 661.8 G/min
- joseon ningbo > busan: first 1011G / 679G / 402G (favourable / normal / adverse), repeat 836.2 / 757.5 / 688.5 G/min
- japan sakai > kagoshima: first 1467G / 612G / 2G (favourable / normal / adverse), repeat 934.2 / 716.5 / 593.9 G/min

## Not measured yet (M5)
- Capture vs trade income (§10.1): the slice has auto-combat only, which never captures; capture comes with real-time combat (M5).
- Trading posts (§5.1 premium cut) exist only as a premium in the same-port check; no post can be built yet.

_Generated by tools/econ_sim.gd in 942.2 s (repeats=6, scope=slice)._
