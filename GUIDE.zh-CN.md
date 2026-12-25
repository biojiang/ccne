# CCNE 中文操作指南与三株大肠杆菌验证记录

[English](GUIDE.en.md)

适用版本为开发分支 `codex/genome-workflow`，验证代码版本为 `ef564037`。本指南使用 Linux x86_64 环境。除安装示例外，所有相对路径均以 CCNE 根目录为起点。示例服务器的根目录为 `/data/codex/ccne`。

## 1. 选择入口

| 命令 | 用途 | 入口与输出 |
|---|---|---|
| `ccne-fast` | 原版快速估计 | 读取测序文件清单和物种信息。结果写入用户指定的文本文件 |
| `ccne-acc` | 原版基于组装的估计 | 读取测序文件和组装文件。结果写入用户指定的文本文件 |
| `ccne-genome` | 全基因组流程 | 接收双端 FASTQ 清单，输出每个样本的独立目录和批次汇总 |
| `ccne-matrix` | 同种菌株的跨样本比较 | 接收已完成的批次目录，生成同源基因簇矩阵 |

新版精简包包含后两个入口。两个原版入口使用完整源码仓库中的程序及其原有配置。本指南沿用原版的输入输出说明，三株示例用于查看全基因组报告和矩阵。原版专项分析及基因拷贝数与质粒定位的联合分析不在本次实测范围内。

## 2. 安装与检查

安装前先确认系统架构及 Perl、Bash 可用。安装路径宜在部署前确定，运行环境中的解释器路径会在首次安装时重定位。

```bash
uname -sm
perl -v
bash --version
```

### 2.1 精简包

从包含一个核心归档及所需组件的发布目录开始。校验清单和归档应来自同一次构建。

```bash
release="$PWD"
sha256sum -c --ignore-missing SHA256SUMS
core=(ccne-linux-x86_64-*.tar.gz)
tar -xzf "${core[0]}"
cd "${core[0]%.tar.gz}"
```

按任务选装组件，安装脚本会核验归档、解包并检查程序版本。运行时无需激活 Conda。

| 组件 | 用途 | 配置 |
|---|---|---|
| 核心包 | 质控、SPAdes 组装、Prodigal 预测、报告展示 | 单独使用 SPAdes 时需 Python 3.8 或更新版本 |
| `coverage` | 计算覆盖度和 GC 校正 | 逐基因拷贝数报告所需 |
| `bakta` | 默认功能注释 | 使用兼容的 Bakta Light 数据库 |
| `panaroo` | 同种菌株的同源基因簇矩阵 | 使用已完成的样本结果 |
| `mob-suite` | 可选序列来源报告 | 使用已初始化的参考库 |

安装示例使用核心包和默认注释组件。

```bash
scripts/install-runtime.sh coverage "$release"
scripts/install-runtime.sh bakta "$release"
scripts/install-runtime.sh panaroo "$release"
```

现有安装可直接使用。若需要迁移运行环境，应在新路径重新安装组件。版本清单、数据库官方链接和离线配置见 [安装与配置](INSTALL.zh-CN.md)。

### 2.2 外置数据库

默认数据库根目录为 `db/`。指定 `--db-root DIR` 后，程序在该目录下查找 `bakta/db-light/` 和 `mob-suite/`。专用路径参数优先于根目录设置。Bakta 的优先顺序为 `--bakta-db`、`BAKTA_DB`、根目录的默认布局。

配置时可用 `ccne-genome` 的独立数据库安装入口。已有完整数据库会被复用。安装失败时，程序保留已有目标，未完成的内容不会发布为可用数据库。部署前可通过 `--help` 检查支持的数据库名称。

```bash
bin/ccne-genome --download-db bakta --db-root /data/db/ccne
```

本服务器已配置 Bakta 1.11.4 与 Light 6.0。若已有数据库，使用其实际路径即可。服务器此前访问 Zenodo 直链遇到 HTTP 403，离线部署可使用已经初始化的完整目录。当前安装在 `db/bakta/db-light/`。

### 2.3 检查四个入口

```bash
bin/ccne-fast --help
bin/ccne-acc --help
bin/ccne-genome --help
bin/ccne-matrix --help
```

只检查帮助页可以验证入口能否加载。它不会验证测序分析结果。当前服务器的 `ccne-acc` 因缺少 `Math::CDF` 在 Perl 编译阶段退出，此问题发生在读取样本之前。

## 3. 原版 ccne-fast 与 ccne-acc

两者均沿用原版的样本清单和文本结果格式。原版完整参数列表见仓库 [README](README.md) 的 Usage 和 Running 章节。

| 项目 | ccne-fast | ccne-acc |
|---|---|---|
| 样本信息 | 样本编号和 FASTQ 路径 | 样本编号、FASTQ 路径和对应组装 |
| 参考信息 | 物种对应的管家基因 | 组装参考 |
| 输出 | 样本编号、参考和目标覆盖度、标准差、拷贝数估计 | 样本编号、参考和目标覆盖度、拷贝数估计 |

两个旧命令的结果文件由用户指定，使用自己的列名。新版 HTML 报告和同源基因矩阵的输入要求见后文。原版结果不能直接作为新版批次目录使用。

## 4. 三株大肠杆菌示例

### 4.1 下载示例结果

[下载三株大肠杆菌示例包](docs/examples/ecoli-reports.zip)（约 2.7 MiB）。压缩包包含 14 份英文 HTML、14 份对应的 TSV 和 Panaroo 原始统计。只需浏览器即可查看，无需安装 CCNE。包内不含原始 FASTQ、组装序列或数据库。

1. 在在线指南中点击下载链接，保存为 `ecoli-reports.zip`。若使用离线指南，压缩包位于 `docs/examples/`。从其他电脑复制指南时，请连同 `examples` 目录一起复制。
2. 在下载目录中校验文件。Windows PowerShell 使用 `Get-FileHash .\ecoli-reports.zip -Algorithm SHA256`。Linux 使用 `sha256sum ecoli-reports.zip`。结果应与下方摘要一致，大小写均可。
3. Windows 右键点击压缩包并选择“全部解压缩”。Linux 使用 `unzip ecoli-reports.zip`。保留完整目录结构，确保顶部导航能打开同目录的其他报告。
4. 在解压目录中打开 `ecoli-reports/_summary/sample_summary.html`，启用 JavaScript。若页面只显示表头，请确认已完整解压并允许本地脚本运行。

`3069959f38f5c9e0bc8333a16036246720f3f70857314b4843b78840bbdd612a`

### 4.2 从样本汇总找到矩阵记录

1. 在样本汇总中搜索 `MG1655`。该行的 `run_status` 为 `completed`，`predicted_genes` 为 4,975。清空搜索框后应显示三行。
2. 打开 `MG1655/gene_copy_number.html` 查看单样本表。通过顶部导航切换到重复组表。示例使用历史单样本报告，字段布局与新版略有差异。
3. 进入 `_summary/orthogroup_matrix_annotated/`，打开 `orthogroup_copy_number_matrix.html`。展开 **Panaroo summary statistics**，核对 Total genes 为 4,724。默认筛选 **Different statuses** 显示 557 个簇。
4. 选择 **All orthogroups**，搜索 `group_0`。在表格视图中核对该行的 MG1655、W3110、BW25113 数值分别为 1.0000、1.1169 和 1.0938。按完整簇 ID 核对，搜索也会匹配包含该字符串的其他行。
5. 搜索 `group_2885`，点击热图中的斜纹单元格定位到表格。对应的状态矩阵中，MG1655 和 BW25113 均为 `unresolved_gene`，数值表中均为 `NA`。W3110 的状态为 `estimated`，数值为 1.7143。
6. 在同目录的 TSV 中按簇 ID 和样本列名核对。HTML 搜索和分页仅影响页面显示，导入电子表格时选择 UTF-8 和制表符分隔。

### 4.3 样本及清单

三株均为大肠杆菌 K-12 实验室株。数据目录为 `validation/ecoli/`，清单为 `validation/ecoli/samples.tsv`。

| 样本 | 测序编号 | 现有组装长度（bp） | 基因特征行数 |
|---|---|---:|---:|
| MG1655 | DRR171212 | 5,062,502 | 4,975 |
| W3110 | SRR306102 | 4,549,274 | 4,454 |
| BW25113 | ERR10183273 | 4,848,595 | 4,661 |

清单为无表头 TSV，列之间使用制表符。第 1 列是唯一的样本 ID，第 2、3 列是 R1 和 R2。第 4 列可填写已有的未压缩 FASTA。相对路径以清单所在目录为基准。

```text
MG1655	reads/DRR171212_1.fastq.gz	reads/DRR171212_2.fastq.gz
W3110	reads/SRR306102_1.fastq.gz	reads/SRR306102_2.fastq.gz
BW25113	reads/ERR10183273_1.fastq.gz	reads/ERR10183273_2.fastq.gz
```

样本 ID 以字母或数字开头，后续可使用字母、数字、下划线、点和连字符。空行和以 `#` 开头的注释行会被忽略。不要在 R1、R2 两列填写同一文件。

### 4.4 先检查输入

```bash
cd /data/codex/ccne
bin/ccne-genome --in validation/ecoli/samples.tsv --check-input
```

三株示例返回 `3 valid sample(s)`。该检查覆盖清单结构、文件是否存在、非空及可读性。FASTQ 内容完整性、配对顺序、数据库及程序版本需要另外检查。

### 4.5 查看已有结果

三株的现有结果位于 `validation/ecoli/results/`。打开 `_summary/sample_summary.html` 可以查看样本状态和组装统计。用浏览器打开 HTML 文件即可离线查看。把整组报告复制到其他电脑时，保留同目录文件，便于使用顶部导航。

新版逐基因汇总表位于 `validation/ecoli/report-check.n1AKMM/_summary/gene_copy_number.html`。它从原始报告和注释文件生成，保留原来的 26 列，追加了 `annotation`。原始批次的单样本报告仍采用旧版列布局。

## 5. ccne-genome 参数与运行行为

程序从样本清单依次处理样本。默认使用 SPAdes 组装、Bakta 功能注释。已有组装可作为清单第 4 列提供。组装与比对使用同一批质控后的双端 Reads。

| 参数 | 作用 |
|---|---|
| `--in` | 输入 TSV 清单 |
| `--out` | 新的输出目录 |
| `--cpus` | 工作线程数，默认 1 |
| `--check-input` | 检查清单和输入文件后退出 |
| `--annotator` | 默认 `bakta`，可选 `prodigal` 仅做 CDS 预测 |
| `--annotation-only` | 仅保留组装和注释流程 |
| `--min-mapq` | 比对质量阈值，默认 20 |
| `--min-confident-fraction` | 高置信比对比例阈值，默认 0.8 |
| `--plot-mapping` | 输出逐基因、逐 contig 的 SVG 及索引 |
| `--predict-origin` | 可选来源报告，分类含义见第 6 节 |
| `--orthogroup-matrix` | 生成同种菌株的同源基因簇矩阵 |
| `--resume` | 继续同一批次，并检查和复用中间结果 |
| `--db-root`、`--bakta-db`、`--origin-db` | 配置数据库目录 |

`--annotation-only` 与 `--plot-mapping`、`--orthogroup-matrix` 互斥。矩阵要求至少两个同种样本。启用可选功能后，输出文件会相应增加。

### 5.1 软件接口示例

下面的示例使用项目中的模拟数据，仅检查组装结果读取、CDS 预测、批次报告和续跑。示例文件位于本服务器的历史验证目录。另一台机器上应替换为自己的测试清单路径。

```bash
demo=validation/history/server-tmp/tmp.7VM8eCumPI/samples-reuse.tsv
out=tmp/guide-demo
bin/ccne-genome --in "$demo" --out "$out" --annotation-only --annotator prodigal --cpus 2
bin/ccne-genome --in "$demo" --out "$out" --annotation-only --annotator prodigal --cpus 2 --resume
```

首次运行请使用不存在的输出目录。成功后检查 `_summary/gene_features.html` 和 `_summary/sample_summary.html`。重复运行时，日志中的 `Reuse completed sample` 和 `Reuse batch summary` 表明程序复用了已完成的结果。

### 5.2 断点恢复

`_ccne/run.json` 保存批次配置，样本的 `.ccne-checkpoints/` 保存各阶段状态。续跑需要沿用原样本 ID、顺序、分析选项和软件环境。线程数可以调整。更正输入文件后，程序会通过文件签名检查受影响的阶段。

首次运行若有样本失败，程序会继续处理其他样本，最后返回非零退出码。先查看 `_summary/sample_summary.tsv` 的 `run_status` 和 `error` 列，再检查该样本的隐藏工作目录。更换样本集合或分析配置时使用新目录。

## 6. 阅读单样本报告

| 输出 | 内容 |
|---|---|
| `assembly.fasta` | 组装序列 |
| `genes.gff` | 特征 ID、坐标、链方向和注释 |
| `genes.fna`、`proteins.faa` | 特征核苷酸序列和蛋白序列 |
| `gene_copy_number.tsv` | 逐基因结果 |
| `repeat_gene_groups.tsv` | 重复基因组的合并结果 |
| `coverage/` | 质控、比对、深度与 GC 校正的中间文件 |
| `mapping_plots/index.html` | 可选的 SVG 查看入口 |
| `contig_origin.tsv`、`gene_origin.tsv` | 可选来源报告 |

### 6.1 逐基因表

- `sample_id` 与 `gene_id` 共同标识一条记录。不同样本可能使用相同的基因编号。
- `contig`、`start`、`end` 和 `strand` 给出组装序列上的位置。坐标从 1 开始，两端均包含。
- `annotation` 优先采用 GFF3 的 `product`，其次采用 `Name`。两者都缺失时记为 `NA`。
- `gene_median_depth`、`contig_median_depth` 和 `reference_median_depth` 分别表示基因、所在 contig 和全组装的校正后中位深度。
- `copy_number_estimate` 是以全组装深度为基准的估计值。它可以是小数。局部比值由 `gene_to_contig_depth_ratio` 单独记录。
- `status` 说明估计是否可用。低比对置信度、无覆盖或属于重复组等情况需要结合对应状态阅读。缺失值 `NA` 与数值 0 有不同含义。

### 6.2 重复组和比对图

重复组编号在单个样本内有效。成员的独立估计可能为 `NA`，组级结果可在 `repeat_gene_groups.tsv` 中查阅。比对图使用原始 contig 坐标。基因图用红框标出对应区间，图中还展示校正前后的深度。

### 6.3 来源标签

来源表中的 `plasmid_predicted` 表示预测为质粒，`chromosome_candidate` 表示候选染色体，`unknown` 表示来源未确定。标签来自所在 contig 的预测，不能作为已确认的物理定位。三株示例的历史运行没有启用该项。

## 7. 跨样本结果与 ccne-matrix

`_summary/sample_summary.tsv` 每个样本一行。`_summary/gene_copy_number.tsv` 是逐基因纵向汇总。矩阵则以同源基因簇为行，以样本为列。

独立的 `ccne-matrix` 接收一个已完成的批次根目录，要求其中包含样本目录与 `_summary/`。输出目录默认是 `_summary/orthogroup_matrix/`。已有同名目录时需另选输出位置。程序使用 Panaroo 归组，矩阵对应的是同一批次中的 CDS。可用 `bin/ccne-matrix --help` 查看输入目录、输出目录和线程参数。

三株示例的新版矩阵位于 `validation/ecoli/results/_summary/orthogroup_matrix_annotated/`。打开其中的 `orthogroup_copy_number_matrix.html` 即可浏览。

| 文件 | 如何查看 |
|---|---|
| `orthogroup_copy_number_matrix.tsv` | 簇 ID、注释、成员数、长度统计和各样本估计 |
| `orthogroup_status_matrix.tsv` | 按簇 ID 和样本列名核对估计状态 |
| `orthogroup_members.tsv` | 查看簇成员的原始基因编号、坐标、长度和注释 |
| `orthogroup_summary.tsv` | 查看每个簇的成员数及检出和估计成功的样本数 |
| `unassigned_genes.tsv` | 查看未归组 CDS 和非 CDS 特征 |
| `panaroo_samples.tsv` | 查看样本映射和归组计数，完整的矩阵运行目录中提供 |

新版矩阵在样本列前增加七列。它们分别是代表性注释、检出样本数、CDS 成员数、每个检出样本的平均 CDS 数，以及最短、最长和平均 CDS 长度。长度单位为 bp。数值表和状态表的样本列起始位置不同，关联时使用簇 ID 和列名。与保留字段同名的样本加 `sample:` 前缀。

`not_detected` 对应已处理样本未检出该簇，数值为 0。无法可靠估计的单元格为 `NA`。其中 `unresolved_gene` 表示有成员无法独立定量或被归组工具标记。

## 8. HTML 使用说明

新版的最终 TSV 报告均有同名 HTML 页面，内嵌表数据。浏览器需启用 JavaScript。

1. 在搜索框输入样本 ID、基因 ID、注释关键词或状态，页面会在全部列中查找。
2. 点击列名排序，再次点击切换升降序。空值和 `NA` 放在末尾。
3. 使用每页 50、100 或 250 行的选项，再通过上一页、下一页浏览。
4. 用同目录导航切换报告。比对图索引中的文件名可打开相应 SVG。
5. 如需在 R 或 Python 中继续分析，使用原始 TSV。HTML 的分页只影响页面展示。

### 8.1 矩阵状态热图

如果矩阵目录含有 panaroo/summary_statistics.txt，展开任一矩阵报告标题下的 **Panaroo summary statistics** 即可查看原始统计。

所有报告界面均使用英文。ccne-genome 在每个样本和批次汇总完成时自动生成 HTML，断点续跑时也会刷新复用结果的报告。ccne-matrix 在矩阵完成时生成 HTML。ccne-fast 和 ccne-acc 沿用原有输出格式。

拷贝数矩阵和状态矩阵的 HTML 默认显示状态有差异的同源基因簇。可切换到全部簇，或筛选含未检出、含无法估计及全部已估计的簇。绿色表示已估计，灰色表示未检出，斜纹表示无法估计。悬停或用键盘聚焦单元格可查看状态原因。点击单元格会切换到原表并定位对应记录。切换视图时保留搜索和筛选条件。

## 9. 测试记录

本次验证在服务器上执行，覆盖四个命令的帮助入口、清单检查、程序回归测试和已有报告一致性检查。真实样本的历史测试与本次检查分开列出。

| 项目 | 结果 |
|---|---|
| 程序回归测试 | 9 个测试文件，186 项全部通过 |
| 命令入口 | `ccne-fast`、`ccne-genome`、`ccne-matrix` 的帮助页正常 |
| `ccne-acc` | 缺少 `Math::CDF`，帮助入口退出码 2 |
| 三株清单 | 常规检查和矩阵模式清单检查均通过 |
| 参数错误处理 | 拒绝不兼容的选项组合，拒绝缺少批次汇总的矩阵输入 |
| 模拟样本 | 仅注释模式及断点续跑通过，生成 HTML 汇总 |
| 已有 HTML | 23 份报告的表头和全部单元格与源 TSV 一致 |
| 历史真实数据 | 三株均完成核心流程，现有矩阵包含 4,724 个簇和 13,146 个已归组 CDS |
| 来源预测和比对图 | 已有模拟测试记录，三株历史批次未启用 |
| 原版定量及联合定位 | 本次未执行 |

三株示例的矩阵有 14,172 个样本单元格，其中 13,121 个为 `estimated`，1,032 个为 `not_detected`，19 个为 `unresolved_gene`。这些数字描述输出完整性。估计的准确度还需要独立基准评估。

复查软件回归测试时，在源码仓库根目录执行以下命令。

```bash
TMPDIR="$PWD/tmp" prove -l t/*.t
```

当前服务器的模拟续跑日志位于 `tmp/guide-check.1COPRk/`，新版真实数据汇总位于 `validation/ecoli/report-check.n1AKMM/_summary/`。
