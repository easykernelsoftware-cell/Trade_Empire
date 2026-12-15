# Economy simulator report (M2)

Rules: the game's own World / Trade / Market / Voyage code. Round trips A -> B -> A from a fresh world, start gold 1000G,
8 s of trading per port visit, greedy cargo planner (a lower bound for a player), no AI traders (M5).
First = first round trip from a fresh start; repeat = average of the next 6 on the same world (stocks recover only
by game time). pm = G per minute of play. per 1000G = profit per 1000G of working capital (the largest drop of
gold below the trip's starting balance).

## 중국 (명) (start 광저우)

### sloop
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| naha > guangzhou | 503 | 577.4 | 535 | 562 | 636.9 | 231 | 53 |
| guangzhou > xiamen | 911 | 1400.3 | 949 | 400 | 613.4 | 187 | 39 |
| xiamen > guangzhou | 987 | 1517.1 | 1025 | 390 | 597.1 | 181 | 39 |
| guangzhou > naha | 520 | 595.6 | 550 | 519 | 588.8 | 223 | 53 |
| naha > macau | 397 | 470.0 | 419 | 383 | 449.0 | 181 | 51 |
| macau > naha | 306 | 361.3 | 323 | 365 | 428.9 | 185 | 51 |
| xiamen > macau | 362 | 587.9 | 373 | 215 | 348.6 | 126 | 37 |
| ningbo > naha | 402 | 592.6 | 427 | 229 | 337.0 | 155 | 41 |

### caravel (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| naha > guangzhou | 1612 | 1738.0 | 333 | 344 | 375.7 | 126 | 55 |
| xiamen > guangzhou | 1526 | 2249.9 | 359 | 250 | 375.5 | 117 | 40 |
| guangzhou > naha | 1320 | 1423.8 | 309 | 340 | 371.7 | 128 | 55 |
| guangzhou > xiamen | 1657 | 2446.1 | 379 | 243 | 364.3 | 113 | 40 |
| naha > macau | 948 | 1064.7 | 234 | 250 | 282.6 | 95 | 53 |
| macau > naha | 653 | 733.9 | 191 | 233 | 262.5 | 91 | 53 |
| busan > naha | 730 | 975.9 | 364 | 133 | 178.1 | 111 | 45 |
| macau > xiamen | 637 | 1000.5 | 196 | 109 | 172.5 | 64 | 38 |

### junk (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| xiamen > guangzhou | 1488 | 2193.0 | 347 | 212 | 313.9 | 95 | 40 |
| guangzhou > naha | 1256 | 1344.5 | 292 | 286 | 308.3 | 102 | 56 |
| guangzhou > xiamen | 1620 | 2387.8 | 367 | 203 | 301.5 | 94 | 40 |
| naha > guangzhou | 1556 | 1665.3 | 323 | 270 | 290.2 | 95 | 56 |
| macau > naha | 592 | 654.7 | 172 | 191 | 212.1 | 73 | 54 |
| naha > macau | 887 | 981.3 | 216 | 191 | 211.8 | 70 | 54 |
| busan > ningbo | 766 | 1022.8 | 353 | 87 | 116.2 | 72 | 45 |
| naha > busan | 951 | 1249.5 | 397 | 88 | 116.1 | 68 | 46 |

**Two routes with their own reason (§11.4):** PASS. naha > guangzhou is the best repeat route (636.9 G/min); guangzhou > xiamen is 4 % behind (613.4 G/min) but has more first-trip profit per 1000G (949 vs 535).
Same-region top-3 spread of repeat G/min (§5.4 target <= 20 %): east_asia 30 % (636.9 / 613.4 / 449.0)

## 한국 (조선) (start 부산)

### sloop
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| naha > guangzhou | 447 | 540.1 | 479 | 471 | 562.0 | 206 | 50 |
| guangzhou > xiamen | 862 | 1373.4 | 894 | 346 | 550.5 | 169 | 38 |
| guangzhou > naha | 460 | 555.0 | 487 | 437 | 521.7 | 200 | 50 |
| xiamen > guangzhou | 938 | 1493.9 | 969 | 322 | 513.1 | 160 | 38 |
| busan > naha | 572 | 827.2 | 666 | 267 | 386.1 | 230 | 42 |
| naha > macau | 350 | 435.3 | 373 | 308 | 380.7 | 156 | 49 |
| macau > naha | 236 | 292.5 | 253 | 307 | 379.1 | 162 | 49 |
| ningbo > busan | 632 | 927.0 | 710 | 246 | 361.1 | 201 | 41 |

### caravel (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| naha > guangzhou | 1429 | 1627.1 | 311 | 284 | 327.1 | 114 | 52 |
| guangzhou > xiamen | 1537 | 2356.7 | 364 | 202 | 314.8 | 100 | 39 |
| guangzhou > naha | 1156 | 1316.9 | 279 | 255 | 294.5 | 105 | 52 |
| xiamen > guangzhou | 1715 | 2626.6 | 387 | 182 | 283.8 | 96 | 39 |
| busan > naha | 831 | 1159.7 | 406 | 149 | 208.8 | 127 | 43 |
| ningbo > busan | 953 | 1350.2 | 426 | 142 | 202.1 | 121 | 42 |
| naha > busan | 1112 | 1550.9 | 468 | 143 | 200.4 | 119 | 43 |
| naha > macau | 794 | 939.9 | 208 | 156 | 185.9 | 65 | 50 |

### junk (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| guangzhou > xiamen | 1502 | 2299.7 | 354 | 161 | 247.9 | 81 | 39 |
| naha > guangzhou | 1371 | 1549.5 | 295 | 210 | 239.1 | 80 | 53 |
| xiamen > guangzhou | 1680 | 2570.9 | 374 | 152 | 234.0 | 76 | 39 |
| guangzhou > naha | 1099 | 1241.5 | 263 | 191 | 217.5 | 75 | 53 |
| busan > naha | 786 | 1080.4 | 380 | 111 | 153.1 | 92 | 44 |
| ningbo > busan | 910 | 1269.1 | 399 | 100 | 139.2 | 81 | 43 |
| naha > busan | 1067 | 1466.0 | 441 | 101 | 138.4 | 80 | 44 |
| busan > ningbo | 872 | 1217.1 | 396 | 96 | 133.5 | 85 | 43 |

**Two routes with their own reason (§11.4):** PASS. naha > guangzhou is the best repeat route (562.0 G/min); guangzhou > xiamen is 2 % behind (550.5 G/min) but has more first-trip profit per 1000G (894 vs 479).
Same-region top-3 spread of repeat G/min (§5.4 target <= 20 %): east_asia 31 % (562.0 / 550.5 / 386.1)

## 일본 (start 나가사키)

### sloop
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| nagasaki > naha | 434 | 649.5 | 451 | 362 | 537.7 | 183 | 40 |
| naha > nagasaki | 453 | 678.4 | 471 | 346 | 513.5 | 176 | 40 |
| nagasaki > hirado | 478 | 796.8 | 527 | 297 | 495.1 | 188 | 36 |
| hirado > nagasaki | 531 | 884.2 | 563 | 282 | 470.0 | 178 | 36 |
| hirado > sakai | 563 | 783.3 | 591 | 198 | 276.1 | 191 | 43 |
| sakai > hirado | 515 | 715.5 | 561 | 188 | 262.7 | 180 | 43 |
| izuhara > nagasaki | 176 | 293.0 | 185 | 42 | 69.9 | 52 | 36 |
| nagasaki > izuhara | 167 | 279.1 | 180 | 40 | 66.6 | 52 | 36 |

### caravel (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| nagasaki > hirado | 762 | 1269.4 | 298 | 198 | 330.2 | 127 | 36 |
| hirado > nagasaki | 789 | 1315.5 | 314 | 183 | 304.4 | 114 | 36 |
| nagasaki > naha | 876 | 1256.2 | 249 | 206 | 297.6 | 98 | 41 |
| naha > nagasaki | 993 | 1421.7 | 274 | 190 | 274.5 | 90 | 41 |
| hirado > sakai | 598 | 804.8 | 376 | 136 | 182.9 | 124 | 44 |
| sakai > hirado | 509 | 683.6 | 361 | 128 | 172.3 | 121 | 44 |
| izuhara > nagasaki | 159 | 265.8 | 126 | 9 | 14.9 | 11 | 36 |
| nagasaki > izuhara | 149 | 248.1 | 121 | 7 | 11.4 | 9 | 36 |

### junk (capital 5000G)
| route | first G | first pm | first per 1000G | repeat G | repeat pm | repeat per 1000G | round trip s |
|---|---:|---:|---:|---:|---:|---:|---:|
| nagasaki > hirado | 732 | 1219.4 | 285 | 168 | 280.2 | 106 | 36 |
| nagasaki > naha | 836 | 1191.1 | 236 | 179 | 255.4 | 84 | 42 |
| hirado > nagasaki | 759 | 1265.5 | 298 | 153 | 254.4 | 94 | 36 |
| naha > nagasaki | 953 | 1356.8 | 260 | 151 | 216.7 | 70 | 42 |
| hirado > sakai | 552 | 730.4 | 336 | 92 | 121.9 | 81 | 45 |
| sakai > hirado | 462 | 611.4 | 323 | 89 | 118.0 | 82 | 45 |

**Two routes with their own reason (§11.4):** PASS. nagasaki > naha is the best repeat route (537.7 G/min); nagasaki > hirado is 8 % behind (495.1 G/min) but has more first-trip profit per 1000G (527 vs 451).
Same-region top-3 spread of repeat G/min (§5.4 target <= 20 %): east_asia 49 % (537.7 / 495.1 / 276.1)

## Round trips until the gold buys the next ship (§5.4 target 6-10, profit reinvested)
- ming: naha > guangzhou, gold reaches the caravel's 2500G after **3** round trips (2.6 min of play)
- joseon: naha > guangzhou, gold reaches the caravel's 2500G after **3** round trips (2.5 min of play)
- japan: nagasaki > naha, gold reaches the caravel's 2500G after **4** round trips (2.7 min of play)

## Same-port immediate round trip (§5.2, §11.4)
Every port x good x premium [1000, 500, 700, 200] x game day 0-27; at the target stock quantity 1, 5 and every whole unit, plus
fractional, low and high stocks (target - 0.37, 1.25, 2.5, 1.6 x target + 0.37; 1 unit and the whole stock). Real Market.trade calls: 331744 cases.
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
Bought by the planner on some route of some faction: ["ginseng", "silver", "rice", "copper", "silk", "ginger", "porcelain", "tea", "lacquerware", "raw_silk"]. Never bought: **none**.

## Stock shock (every market 30 % off target at the start, as AI traders could leave it)
Favourable: producers 30 % over target, other markets 30 % under. Adverse: the reverse.
- ming naha > guangzhou: first 731G / 503G / 323G (favourable / normal / adverse), repeat 698.9 / 636.9 / 586.7 G/min
- joseon naha > guangzhou: first 713G / 447G / 300G (favourable / normal / adverse), repeat 622.5 / 562.0 / 518.9 G/min
- japan nagasaki > naha: first 1031G / 434G / 74G (favourable / normal / adverse), repeat 662.7 / 537.7 / 479.8 G/min

## Not measured in M2
- Capture vs trade income (§10.1): combat arrives in M3.
- Trading posts (§5.1 premium cut) exist only as a premium in the same-port check; no post can be built yet.

_Generated by tools/econ_sim.gd in 315.8 s (repeats=6)._
