# 临时 agent 的 band 名称（1980-1990）

> 本文为上游 issue 归档记录，仅供追溯参考；issue 编号与文件名保持原样。

**Issue：** [#801](https://github.com/musey168/museloop/issues/801)
**相关：** [design.md](design.md)

本清单提供 [design.md](design.md) 中 ADR-8 定义的 `<Band>-<purpose>-<hex4>` 命名格式里 `<Band>` 这一段。它记录的是已发布的 E1 清单；[第 9 节 Q6](design.md#9-待批决策等待维护者确认) 中的提案尚待维护者确认。它并不主张维护者已经批准。

## 筛选规则

1. **年代与知名度。**
   - 必须是摇滚**乐队**，而不是独唱艺人。
   - 任意摇滚子类型都算：硬摇滚、重金属、华丽摇滚、新浪潮、后朋克、另类摇滚或学院摇滚。
   - 乐队必须有一张广为人知的专辑或一首热门单曲，发行年份在 **1980-1990（含）** 之间。
   - 更早成立的乐队，如果其最知名的作品落在该窗口内，也符合条件（例如 AC/DC，*Back in Black*，1980）。
   - 只有在发行物及其年份都很有把握时才收录；任何不确定的一律排除。
2. **归一化。**
   - 去掉开头的「The」。
   - 去掉空格、标点和变音符号，并把单词转为 CamelCase（`AC/DC` 变成 `ACDC`；`Guns N' Roses` 变成 `GunsNRoses`；`R.E.M.` 变成 `REM`）。
   - 首字母缩写保持全大写（`INXS` 仍是 `INXS`）。
   - 把开头的数字拼写成单词（`10,000 Maniacs` 变成 `TenThousandManiacs`）。
   - 当全名超过 24 个字符时，可以使用乐队广泛通用的简称（Orchestral Manoeuvres in the Dark 变成 `OMD`）。
   - 结果必须匹配 `^[A-Z][A-Za-z0-9]{1,23}$`。
3. **唯一性。**
   - 归一化后的名称忽略大小写后互不相同。
   - 归一化后的名称不得与 museloop 内置 profile 名重名（忽略大小写）。以只读方式核对：
     - `git ls-tree --name-only origin/main src/museloop/agent_store/`（在 museloop 仓库的本地克隆上执行）
4. **日志安全排除项。**
   - 这是一条基于人工判断的规则，不是语义检测或恶意软件黑名单。它排除那些「显而易见的字面含义」指向暴力、武器、疾病、毒品或性内容，或者容易被误读为安全告警的名称（例如 Anthrax、Slayer、Megadeth、Poison、Venom），因为这些名称会出现在日志、看板和告警里，可能让人惊慌或触发安全工具。
   - 每一项排除都记录在下方的「已排除」表中，并注明它触犯了哪条规则。

### 规则 4：已记录的例外

已建成的 94 名称清单按 E1 原样保留。以下判断项是规则 4 的明确例外，提交维护者确认。该规则并不承诺所有名称都不带任何令人警觉的联想；要改动已发布的清单，属于另一次带对等测试的数据变更。

| 收录名称 | 记录该例外的理由 |
|---|---|
| IronMaiden | 尽管字面上会读成刑具，但这已是确立的乐队名称。 |
| Loverboy | 此处指乐队名称；承认其与性/人口贩卖的联想，而不是声称没有。 |
| QuietRiot | 乐队名称，用的是比喻性的骚动意味，而不是直接的暴力行为。 |
| Scorpions | 动物/乐队名称；间接的武器或安全联想不足以触发全面禁止。 |
| Whitesnake | 乐队名称；承认其与已知恶意软件的相似，不悄悄当作安全。 |
| TenThousandManiacs | 乐队名称，牵涉心理健康/暴力，作为明确例外保留。 |

Slayer/Megadeth/W.A.S.P./Faster Pussycat/Soft Cell/Suicidal Tendencies 被排除，仍是最初的策展选择。差别在于编辑判断，而非客观分类器。这些例外正是为了让该局限可被审查。

## 已收录（94 个名称）

| # | 名称（归一化） | 通用乐队名 | 代表作（年份） |
|---|-------------------|---------------|-------------------------|
| 1 | ACDC | AC/DC | Back in Black (1980) |
| 2 | GunsNRoses | Guns N' Roses | Appetite for Destruction (1987) |
| 3 | BonJovi | Bon Jovi | Slippery When Wet (1986) |
| 4 | DefLeppard | Def Leppard | Hysteria (1987) |
| 5 | IronMaiden | Iron Maiden | The Number of the Beast (1982) |
| 6 | JudasPriest | Judas Priest | Screaming for Vengeance (1982) |
| 7 | MotleyCrue | Mötley Crüe | Shout at the Devil (1983) |
| 8 | VanHalen | Van Halen | 1984 (1984) |
| 9 | Metallica | Metallica | Master of Puppets (1986) |
| 10 | Aerosmith | Aerosmith | Permanent Vacation (1987) |
| 11 | Whitesnake | Whitesnake | Whitesnake (1987) |
| 12 | Europe | Europe | The Final Countdown (1986) |
| 13 | Scorpions | Scorpions | Love at First Sting (1984) |
| 14 | TwistedSister | Twisted Sister | Stay Hungry (1984) |
| 15 | Ratt | Ratt | Out of the Cellar (1984) |
| 16 | Dokken | Dokken | Tooth and Nail (1984) |
| 17 | QuietRiot | Quiet Riot | Metal Health (1983) |
| 18 | Cinderella | Cinderella | Night Songs (1986) |
| 19 | Foreigner | Foreigner | 4 (1981) |
| 20 | Journey | Journey | Escape (1981) |
| 21 | Styx | Styx | Paradise Theatre (1981) |
| 22 | Toto | Toto | Toto IV (1982) |
| 23 | Rush | Rush | Moving Pictures (1981) |
| 24 | Queen | Queen | The Game (1980) |
| 25 | Police | The Police | Synchronicity (1983) |
| 26 | U2 | U2 | The Joshua Tree (1987) |
| 27 | REM | R.E.M. | Document (1987) |
| 28 | TalkingHeads | Talking Heads | Remain in Light (1980) |
| 29 | Pretenders | The Pretenders | Learning to Crawl (1984) |
| 30 | Cure | The Cure | Disintegration (1989) |
| 31 | Smiths | The Smiths | The Queen Is Dead (1986) |
| 32 | Cars | The Cars | Heartbeat City (1984) |
| 33 | Blondie | Blondie | Autoamerican (1980) |
| 34 | Devo | Devo | Freedom of Choice (1980) |
| 35 | DuranDuran | Duran Duran | Rio (1982) |
| 36 | DepecheMode | Depeche Mode | Violator (1990) |
| 37 | NewOrder | New Order | Power, Corruption & Lies (1983) |
| 38 | Eurythmics | Eurythmics | Sweet Dreams (Are Made of This) (1983) |
| 39 | SimpleMinds | Simple Minds | Once Upon a Time (1985) |
| 40 | TearsForFears | Tears for Fears | Songs from the Big Chair (1985) |
| 41 | Yazoo | Yazoo | Upstairs at Eric's (1982) |
| 42 | HumanLeague | The Human League | Dare (1981) |
| 43 | GoGos | The Go-Go's | Beauty and the Beat (1981) |
| 44 | Bangles | The Bangles | Different Light (1986) |
| 45 | Heart | Heart | Heart (1985) |
| 46 | Genesis | Genesis | Invisible Touch (1986) |
| 47 | Yes | Yes | 90125 (1983) |
| 48 | Asia | Asia | Asia (1982) |
| 49 | CheapTrick | Cheap Trick | Lap of Luxury (1988) |
| 50 | Dio | Dio | Holy Diver (1983) |
| 51 | SkidRow | Skid Row | Skid Row (1989) |
| 52 | Warrant | Warrant | Dirty Rotten Filthy Stinking Rich (1989) |
| 53 | Winger | Winger | Winger (1988) |
| 54 | Tesla | Tesla | The Great Radio Controversy (1989) |
| 55 | Kix | Kix | Blow My Fuse (1988) |
| 56 | LosLobos | Los Lobos | How Will the Wolf Survive? (1984) |
| 57 | StrayCats | Stray Cats | Built for Speed (1982) |
| 58 | ThompsonTwins | Thompson Twins | Into the Gap (1984) |
| 59 | ABC | ABC | The Lexicon of Love (1982) |
| 60 | Squeeze | Squeeze | East Side Story (1981) |
| 61 | XTC | XTC | English Settlement (1982) |
| 62 | Housemartins | The Housemartins | London 0 Hull 4 (1986) |
| 63 | Smithereens | The Smithereens | Especially for You (1986) |
| 64 | Replacements | The Replacements | Let It Be (1984) |
| 65 | HuskerDu | Hüsker Dü | Zen Arcade (1984) |
| 66 | Pixies | Pixies | Doolittle (1989) |
| 67 | SonicYouth | Sonic Youth | Daydream Nation (1988) |
| 68 | DinosaurJr | Dinosaur Jr. | Bug (1988) |
| 69 | INXS | INXS | Kick (1987) |
| 70 | CrowdedHouse | Crowded House | Crowded House (1986) |
| 71 | SplitEnz | Split Enz | True Colours (1980) |
| 72 | MenAtWork | Men at Work | Business as Usual (1981) |
| 73 | Aha | a-ha | Hunting High and Low (1985) |
| 74 | CultureClub | Culture Club | Colour by Numbers (1983) |
| 75 | FrankieGoesToHollywood | Frankie Goes to Hollywood | Welcome to the Pleasuredome (1984) |
| 76 | SpandauBallet | Spandau Ballet | True (1983) |
| 77 | PsychedelicFurs | The Psychedelic Furs | Talk Talk Talk (1981) |
| 78 | EchoAndTheBunnymen | Echo & the Bunnymen | Ocean Rain (1984) |
| 79 | SiouxsieAndTheBanshees | Siouxsie and the Banshees | Kaleidoscope (1980) |
| 80 | Alarm | The Alarm | Declaration (1984) |
| 81 | TenThousandManiacs | 10,000 Maniacs | In My Tribe (1987) |
| 82 | TalkTalk | Talk Talk | It's My Life (1984) |
| 83 | Erasure | Erasure | The Innocents (1988) |
| 84 | BigCountry | Big Country | The Crossing (1983) |
| 85 | Berlin | Berlin | Pleasure Victim (1982) |
| 86 | AFlockOfSeagulls | A Flock of Seagulls | A Flock of Seagulls (1982) |
| 87 | Stranglers | The Stranglers | La Folie (1981) |
| 88 | Survivor | Survivor | Eye of the Tiger (1982) |
| 89 | NightRanger | Night Ranger | Midnight Madness (1983) |
| 90 | Loverboy | Loverboy | Get Lucky (1981) |
| 91 | GreatWhite | Great White | Once Bitten (1987) |
| 92 | Autograph | Autograph | Sign in Please (1984) |
| 93 | FireHouse | FireHouse | FireHouse (1990) |
| 94 | OMD | Orchestral Manoeuvres in the Dark | Architecture & Morality (1981) |

## 已排除

| 候选名 | 触犯的规则 / 原因 |
|---|---|
| Anthrax | 日志安全：疾病/生物武器相关词 |
| Slayer | 日志安全：暴力相关词 |
| Megadeth | 日志安全：暴力/武器相关词（大规模死亡） |
| Poison | 日志安全：毒品/毒物相关词 |
| Venom | 日志安全：毒品/毒物相关词 |
| W.A.S.P. | 日志安全：在日志里可能被读成侮辱性称谓或昆虫攻击用语；这种风格化标点也无法干净地归一化 |
| Dead Kennedys | 日志安全：「Dead」加上政治暗杀指向，在日志里读起来是暴力/令人警觉的 |
| Black Flag | 日志安全：带有无政府主义/暴力符号的联想 |
| Faster Pussycat | 日志安全：名称本身带性内容联想 |
| Gang of Four | 日志安全：这是与暴力清洗相关的政治敏感短语；在日志/看板里会令人警觉 |
| Suicidal Tendencies | 日志安全：自残相关词 |
| Butthole Surfers | 日志安全：性/粗俗内容 |
| Soft Cell | 日志安全：代表作专辑名（"Non-Stop Erotic Cabaret"）与性内容相邻；出于谨慎而排除，尽管乐队名本身是中性的 |
| L.A. Guns | 日志安全：归一化后的形式在日志/看板里会读成武器 |
| Joy Division | 日志安全：名称指的是纳粹时期的强制卖淫部队 |
| Pat Benatar | 不是摇滚乐队（规则 1）：独唱艺人 |
| Run-D.M.C. | 不是摇滚乐队（规则 1）：嘻哈 |
| Beastie Boys | 不是摇滚乐队（规则 1）：嘻哈 |
| UB40 | 不是摇滚乐队（规则 1）：雷鬼 |
| Wham! | 不是摇滚乐队（规则 1）：流行 |
| Bananarama | 不是摇滚乐队（规则 1）：流行 |
| Kajagoogoo | 不是摇滚乐队（规则 1）：流行 |
| Level 42 | 不是摇滚乐队（规则 1）：爵士放克/流行 |
| Led Zeppelin | 年代/知名度（规则 1）：所列专辑（*In Through the Out Door*）出自 1979 年，而乐队最知名的作品属于 1970 年代 |
| The Who | 年代/知名度（规则 1）：最知名的作品（*Who's Next*、*Tommy*）属于 1960-1970 年代 |
| The Rolling Stones | 年代/知名度（规则 1）：最知名的作品横跨 1960-1970 年代 |
| Black Sabbath | 年代/知名度（规则 1）：最知名的作品（与 Ozzy Osbourne 合作，1970-1978）属于 1970 年代 |
| Thin Lizzy | 年代/知名度（规则 1）：最知名的作品（*Jailbreak*、"The Boys Are Back in Town"）是 1976 年 |
| Blue Öyster Cult | 年代/知名度（规则 1）：最知名的作品（"(Don't Fear) The Reaper"）是 1976 年 |
| Fleetwood Mac | 年代/知名度（规则 1）：最知名的作品（*Rumours*）是 1977 年 |
| Boston | 年代/知名度（规则 1）：最知名的作品（*Boston*、"More Than a Feeling"）是 1976 年 |
| Ambrosia | 年代/知名度（规则 1）：最知名的作品（"How Much I Feel"、"Biggest Part of Me"）是 1978-1980 年，且该乐队在 1980-1990 这一窗口内并没有足够确定的知名度 |
| Chicago | 年代/知名度（规则 1）：最知名的作品横跨 1970 年代（*Chicago* I-XI）；在一致性复核中撤下，因为它与 Zeppelin/Sabbath/the Stones 属于同一种「最知名作品早于窗口」的模式 |
| Bauhaus | 年代/知名度（规则 1）：该乐队最具标志性、最广为人知的歌曲 "Bela Lugosi's Dead" 是 1979 年的单曲；无法确定其成名期落在 1980-1990 窗口内 |
| Cocteau Twins | 年代/知名度：无法像收录清单那样有把握地确认有一张广为人知的 1980-1990 热门作品达到知名度门槛 |
| Buzzcocks | 年代/知名度：代表作（*Singles Going Steady*）是 1979 年；无法确定有 1980-1990 的代表作 |
| Wire | 年代/知名度：代表作（*Pink Flag*、*Chairs Missing*）是 1977-1978 年；无法确定有 1980-1990 的代表作 |
| X-Ray Spex | 年代/知名度：代表作（*Germfree Adolescents*）是 1978 年；无法确定有 1980-1990 的代表作 |
| UK (band) | 年代/知名度：代表作（*Danger Money*）是 1979 年；无法确定有 1980-1990 的发行物，而且单说「UK」太短/太含糊，难以有意义地归一化 |
| Tubeway Army / Gary Numan | 年代/知名度：代表作（*Replicas*）是 1979 年，且 Gary Numan 主要是独唱艺人而非乐队 |
| The Passions | 年代/知名度：无法确定所列发行物足够广为人知以达到知名度门槛 |

## 校验

下面的手工记录属于历史存档。`test/services/test_ephemeral_band_names.py` 中的 CI 测试会检查 BAND_NAMES 与全部 94 个收录条目一致，且不与内置 profile 冲突。现有的 E1 测试覆盖了数量、忽略大小写的唯一性、保留名组成和冲突重试。完整的保留名组成检查已经固定了 band 段的正则。

以下命令针对收录表的归一化名称列（94 行）执行，在单个 `mktemp -d` 目录下的临时文件中进行（用后删除）。

**1. 每个归一化名称都匹配正则**（不匹配的数量，必须为 0）：

```
$ cut -f1 candidates.tsv | grep -Evc '^[A-Z][A-Za-z0-9]{1,23}$'
0
```

**2. 没有忽略大小写的重复**（`sort -f | uniq -di` 不应输出任何内容）：

```
$ cut -f1 candidates.tsv | sort -f | uniq -di
(no output)
```

**3. 不与内置 profile 名冲突**（对 `src/museloop/agent_store/` 忽略大小写核对；无输出即无冲突）：

```
$ git ls-tree --name-only origin/main src/museloop/agent_store/
# code_supervisor.md developer.md memory_manager.md retrospector.md
# reviewer.md workflow_scout.md

$ cut -f1 candidates.tsv | tr '[:upper:]' '[:lower:]' | sort > band_lc.txt
$ for p in <every profile name above>; do grep -x "$p" band_lc.txt; done
(no output — no clashes)
```

**4. 收录名称的最终数量：**

```
$ wc -l < candidates.tsv
94
```

四项检查全部通过：正则不匹配 0 个、重复 0 个、与 profile 名冲突 0 个、收录名称 94 个。
