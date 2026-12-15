# Economy simulator report (M3)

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
| guangzhou > xiamen | 1000 | 1536.5 | 1053 | 528 | 811.6 | 302 | 39 |
| xiamen > guangzhou | 1092 | 1677.4 | 1137 | 518 | 796.3 | 311 | 39 |
| ningbo > busan | 644 | 908.2 | 678 | 539 | 758.2 | 311 | 43 |
| busan > ningbo | 625 | 881.5 | 689 | 517 | 726.4 | 318 | 43 |
| naha > guangzhou | 426 | 491.5 | 463 | 637 | 724.7 | 301 | 53 |
| guangzhou > naha | 418 | 481.0 | 449 | 586 | 666.4 | 292 | 53 |
| naha > macau | 372 | 440.6 | 406 | 434 | 510.2 | 246 | 51 |
| macau > naha | 257 | 304.3 | 286 | 410 | 481.9 | 250 | 51 |

### caravel (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| xiamen > guangzhou | 1676 | 2478.2 | 492 | 410 | 616.6 | 253 | 40 |
| guangzhou > xiamen | 1769 | 2620.4 | 515 | 407 | 611.3 | 251 | 40 |
| ningbo > busan | 1410 | 1911.9 | 453 | 393 | 534.4 | 230 | 44 |
| guangzhou > naha | 1289 | 1399.0 | 355 | 471 | 516.4 | 213 | 55 |
| naha > guangzhou | 1661 | 1800.4 | 395 | 469 | 513.9 | 204 | 55 |
| busan > ningbo | 1334 | 1809.1 | 462 | 371 | 504.7 | 229 | 44 |
| naha > macau | 994 | 1119.5 | 310 | 354 | 400.5 | 173 | 53 |
| macau > naha | 663 | 747.8 | 251 | 335 | 378.7 | 178 | 53 |

### junk (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| xiamen > guangzhou | 1629 | 2403.1 | 472 | 363 | 538.4 | 217 | 40 |
| guangzhou > xiamen | 1722 | 2542.4 | 498 | 359 | 532.9 | 218 | 40 |
| busan > ningbo | 1276 | 1704.0 | 438 | 342 | 457.1 | 198 | 45 |
| ningbo > busan | 1353 | 1805.6 | 427 | 336 | 449.5 | 188 | 45 |
| guangzhou > naha | 1211 | 1299.7 | 330 | 415 | 447.2 | 179 | 56 |
| naha > guangzhou | 1584 | 1698.7 | 370 | 399 | 430.2 | 164 | 56 |
| naha > macau | 918 | 1016.2 | 280 | 286 | 317.6 | 137 | 54 |
| macau > naha | 587 | 649.9 | 219 | 281 | 312.2 | 144 | 54 |

**Two routes with their own reason (§11.4):** PASS. guangzhou > xiamen is the best repeat route (811.6 G/min); ningbo > busan is 7 % behind (758.2 G/min) but has more profit per round trip (539G vs 528G: fewer port visits, more per voyage left running while away).
Same-region top-3 spread of repeat G/min (§5.4 target <= 20 %): east_asia 11 % (811.6 / 758.2 / 724.7)

## 한국 (조선) (start 부산)

### sloop
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| ningbo > busan | 689 | 1011.2 | 761 | 585 | 856.2 | 339 | 41 |
| busan > ningbo | 670 | 983.4 | 774 | 571 | 835.9 | 344 | 41 |
| guangzhou > xiamen | 951 | 1513.2 | 995 | 466 | 742.6 | 288 | 38 |
| xiamen > guangzhou | 1040 | 1656.2 | 1086 | 436 | 694.4 | 285 | 38 |
| naha > guangzhou | 415 | 503.3 | 442 | 534 | 639.1 | 268 | 50 |
| guangzhou > naha | 363 | 439.8 | 389 | 489 | 586.6 | 263 | 50 |
| naha > macau | 304 | 378.1 | 354 | 350 | 433.2 | 219 | 48 |
| macau > naha | 226 | 281.0 | 252 | 349 | 431.6 | 222 | 49 |

### caravel (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| ningbo > busan | 1579 | 2232.4 | 507 | 430 | 609.8 | 250 | 42 |
| busan > ningbo | 1524 | 2154.5 | 501 | 399 | 566.0 | 247 | 42 |
| guangzhou > xiamen | 1660 | 2552.6 | 524 | 358 | 557.9 | 239 | 38 |
| xiamen > guangzhou | 1883 | 2891.2 | 519 | 313 | 487.7 | 230 | 38 |
| naha > guangzhou | 1463 | 1673.4 | 363 | 381 | 440.9 | 182 | 52 |
| guangzhou > naha | 1100 | 1261.1 | 326 | 381 | 440.5 | 190 | 52 |
| naha > macau | 828 | 982.7 | 275 | 244 | 290.3 | 144 | 50 |
| macau > naha | 513 | 610.2 | 214 | 237 | 282.2 | 144 | 50 |

### junk (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| ningbo > busan | 1525 | 2125.3 | 482 | 378 | 527.9 | 212 | 43 |
| busan > ningbo | 1470 | 2048.6 | 479 | 355 | 495.2 | 210 | 43 |
| guangzhou > xiamen | 1608 | 2466.6 | 505 | 299 | 460.9 | 205 | 39 |
| xiamen > guangzhou | 1839 | 2817.8 | 501 | 282 | 435.2 | 202 | 39 |
| naha > guangzhou | 1391 | 1574.1 | 339 | 315 | 358.0 | 144 | 53 |
| guangzhou > naha | 1027 | 1164.2 | 302 | 300 | 341.0 | 144 | 53 |
| naha > macau | 757 | 883.6 | 245 | 185 | 216.3 | 99 | 51 |
| busan > naha | 712 | 978.1 | 422 | 150 | 206.6 | 151 | 44 |

**Two routes with their own reason (§11.4):** PASS. ningbo > busan is the best repeat route (856.2 G/min); guangzhou > xiamen is 13 % behind (742.6 G/min) but has more first-trip profit per 1000G (995 vs 761).
Same-region top-3 spread of repeat G/min (§5.4 target <= 20 %): east_asia 25 % (856.2 / 742.6 / 639.1)

## 일본 (start 나가사키)

### sloop
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| nagasaki > naha | 387 | 580.3 | 405 | 479 | 713.1 | 273 | 40 |
| naha > nagasaki | 448 | 671.7 | 472 | 465 | 692.2 | 265 | 40 |
| nagasaki > hirado | 457 | 761.9 | 506 | 383 | 637.9 | 286 | 36 |
| hirado > nagasaki | 508 | 846.8 | 527 | 367 | 611.4 | 270 | 36 |
| hirado > sakai | 522 | 727.2 | 617 | 304 | 423.9 | 363 | 43 |
| sakai > hirado | 537 | 747.5 | 591 | 273 | 381.7 | 311 | 43 |
| izuhara > nagasaki | 181 | 302.2 | 192 | 74 | 122.9 | 122 | 36 |
| nagasaki > izuhara | 160 | 267.2 | 194 | 70 | 116.3 | 120 | 36 |

### caravel (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| nagasaki > naha | 925 | 1331.7 | 311 | 378 | 547.9 | 206 | 41 |
| naha > nagasaki | 1089 | 1564.8 | 348 | 352 | 511.2 | 192 | 41 |
| nagasaki > hirado | 756 | 1259.4 | 362 | 298 | 496.6 | 224 | 36 |
| hirado > nagasaki | 777 | 1295.3 | 374 | 284 | 474.1 | 210 | 36 |
| hirado > sakai | 602 | 811.1 | 411 | 233 | 314.8 | 257 | 44 |
| sakai > hirado | 519 | 698.7 | 447 | 212 | 286.0 | 233 | 44 |
| izuhara > nagasaki | 144 | 239.7 | 146 | 36 | 60.4 | 56 | 36 |
| nagasaki > izuhara | 123 | 204.7 | 145 | 32 | 53.8 | 54 | 36 |

### junk (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| nagasaki > naha | 874 | 1247.8 | 291 | 351 | 502.4 | 187 | 42 |
| nagasaki > hirado | 718 | 1196.9 | 341 | 260 | 434.1 | 193 | 36 |
| naha > nagasaki | 1039 | 1481.3 | 326 | 300 | 429.4 | 155 | 42 |
| hirado > nagasaki | 740 | 1232.8 | 350 | 247 | 411.6 | 178 | 36 |
| hirado > sakai | 544 | 720.2 | 357 | 175 | 232.3 | 181 | 45 |
| sakai > hirado | 460 | 609.8 | 387 | 161 | 214.0 | 169 | 45 |

**Two routes with their own reason (§11.4):** PASS. nagasaki > naha is the best repeat route (713.1 G/min); nagasaki > hirado is 11 % behind (637.9 G/min) but has more first-trip profit per 1000G (506 vs 405).
Same-region top-3 spread of repeat G/min (§5.4 target <= 20 %): east_asia 41 % (713.1 / 637.9 / 423.9)

## First round trip on the first route (§5.4 target: 25-40 % of the 1000G start money with the tutorial cargo)
| faction | route | tutorial cargo out / back | tutorial profit | free (greedy) first trip |
|---|---|---|---:|---:|
| ming | guangzhou > xiamen | ginger 20 / tea 10 | 32.5 % (outlay 886G) | 100.0 % |
| joseon | busan > izuhara | transport contract (M3-5) | | |
| japan | nagasaki > hirado | silver 4, lacquerware 2 / raw_silk 2 | 29.4 % (outlay 813G) | 45.7 % |

## Round trips until the gold buys the next ship (§5.4 target 6-10, profit reinvested)
Caravel: the sloop on its best route. Junk: the caravel is bought once the gold also covers 1000G of working capital
and sails as the second fleet (§11.1) on the best caravel route sharing no port with the sloop's; trips are the sloop's,
counted from the caravel's price (a trip under way counts as one, in every column). Sloop alone = the sloop's further
trips, also from the caravel's price, until the gold reaches caravel + junk price without buying (the same wealth).
| faction | sloop route | caravel | caravel route | junk | (bought after) | sloop alone |
|---|---|---:|---|---:|---:|---:|
| ming | guangzhou > xiamen | **6** (3.9 min) | ningbo > busan | **7** (4.5 min) | 2 | 12 |
| joseon | ningbo > busan | **6** (4.1 min) | guangzhou > xiamen | **8** (4.8 min) | 2 | 12 |
| japan | nagasaki > naha | **8** (5.4 min) | hirado > sakai | **11** (miss) (7.0 min) | 3 | 12 |

## Same-port immediate round trip (§5.2, §11.4)
Every port x good x premium [1000, 500, 700, 200] x game day 0-27; at the target stock quantity 1, 5 and every whole unit, plus
fractional, low and high stocks (target - 0.37, 1.25, 2.5, 1.6 x target + 0.37; 1 unit and the whole stock). Real Market.trade calls: 458304 cases.
Worst (closest to zero) net: **-0.11G** at kagoshima/rice day 0 premium 200 bp stock 96.37 qty 1 -> PASS (always a loss)

## Normal-stock price gap (§5.4: <= 2.4 no discount, <= 2.6 largest discount)
| good | no discount | 2 % premium |
|---|---:|---:|
| ginseng | 1.98 | 2.13 |
| rice | 1.65 | 1.78 |
| silver | 1.93 | 2.08 |
| copper | 1.67 | 1.80 |
| lacquerware | 1.68 | 1.81 |
| raw_silk | 1.32 | 1.42 |
| silk | 2.03 | 2.19 |
| porcelain | 2.05 | 2.21 |
| ginger | 1.76 | 1.90 |
| tea | 1.47 | 1.58 |

## Goods no start faction has a reason to buy (§5.4)
Bought by the planner on some route of some faction: ["ginseng", "rice", "silk", "silver", "porcelain", "ginger", "tea", "copper", "lacquerware", "raw_silk"]. Never bought: **none**.

## Stock shock (every market 30 % off target at the start, as AI traders could leave it)
Favourable: producers 30 % over target, other markets 30 % under. Adverse: the reverse.
- ming guangzhou > xiamen: first 1850G / 1000G / 398G (favourable / normal / adverse), repeat 990.5 / 811.6 / 678.0 G/min
- joseon ningbo > busan: first 1025G / 689G / 410G (favourable / normal / adverse), repeat 946.2 / 856.2 / 777.1 G/min
- japan nagasaki > naha: first 1113G / 387G / 55G (favourable / normal / adverse), repeat 886.5 / 713.1 / 588.0 G/min

## Not measured in M3
- Capture vs trade income (§10.1): the slice has auto-combat only, which never captures; capture comes with real-time combat (M5).
- Trading posts (§5.1 premium cut) exist only as a premium in the same-port check; no post can be built yet.

_Generated by tools/econ_sim.gd in 572.1 s (repeats=6)._
