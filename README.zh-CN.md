# CCNE 基因拷贝数估计工具

[English README](README.md) · [中文操作指南](GUIDE.zh-CN.md) · [Linux 安装与配置](INSTALL.zh-CN.md) · [中英文离线文档站](docs/index.html)

CCNE 最初用于估计碳青霉烯酶编码基因的拷贝数。新版增加了全基因组逐基因估计、批次汇总、同源基因簇矩阵和离线 HTML 报告。

## 选择入口

| 命令 | 用途 | 输入 | 输出 |
|---|---|---|---|
| `ccne-fast` | 基于物种参考的快速估计 | 单端或双端 FASTQ 清单 | 指定的文本文件 |
| `ccne-acc` | 基于已有组装的估计 | FASTQ 与对应组装清单 | 指定的文本文件 |
| `ccne-genome` | 全基因组分析与批次汇总 | 双端 FASTQ 清单，可附已有组装 | 单样本目录和 `_summary/` |
| `ccne-matrix` | 比较同种菌株的同源基因簇 | 已完成的批次根目录 | 矩阵、成员表和统计报告 |

## 安装与检查

新版 Linux x86_64 精简包包含后两个入口。系统需要 Perl 和 Bash。按照所需功能安装运行组件，并在安装目录核对命令帮助。原版两个命令使用完整源码仓库。原版的 Bioconda 和源码安装说明见[英文安装章节](README.md#installation)。

```bash
bin/ccne-genome --help
bin/ccne-matrix --help
```

| 组件 | 用途 |
|---|---|
| 核心包 | 读段质控、SPAdes 组装、Prodigal CDS 预测 |
| `coverage` | 深度计算、逐基因估计和比对图 |
| `bakta` | 默认功能注释，需要兼容的 Bakta 数据库 |
| `panaroo` | 同源基因簇归组和矩阵 |
| `mob-suite` | 可选序列来源报告，需要初始化数据库 |

安装步骤、版本、校验与离线配置见[安装指南](INSTALL.zh-CN.md)。

## 输入文件

样本清单为无表头 TSV，每行一个样本，使用制表符分列。原版命令按当前工作目录解析相对路径。新版按清单所在目录解析相对路径。样本编号应唯一。

| 命令 | 单端列顺序 | 双端列顺序 |
|---|---|---|
| `ccne-fast` | 样本 ID、FASTQ | 样本 ID、R1、R2 |
| `ccne-acc` | 样本 ID、FASTQ、组装 FASTA | 样本 ID、R1、R2、组装 FASTA |
| `ccne-genome` | 仅支持双端 | 样本 ID、R1、R2、可选未压缩组装 FASTA |

新版输入示例 `samples.tsv` 与 `reads/` 位于同一目录。

```text
S01	reads/S01_R1.fastq.gz	reads/S01_R2.fastq.gz
```

运行 `bin/ccne-genome --in samples.tsv --check-input` 可检查清单和文件可读性。矩阵入口读取批次目录，要求包含汇总表和各样本的组装、注释及逐基因结果。详见[快速开始](docs/index.html#/zh/gettingstarted/quickstart)。

## 结果与报告

原版输出包含样本编号、参考覆盖度、目标覆盖度和拷贝数估计。快速模式另有覆盖度标准差。新版的主要报告如下。

| 文件 | 内容 |
|---|---|
| `_summary/sample_summary.tsv` | 每个样本的执行状态和统计 |
| `gene_copy_number.tsv` | 逐基因结果、坐标、注释及估计状态 |
| `repeat_gene_groups.tsv` | 重复组成员数和组级结果 |
| `orthogroup_copy_number_matrix.tsv` | 每个同源基因簇的注释、长度统计和各样本估计 |
| `orthogroup_status_matrix.tsv` | 每个矩阵单元格的状态 |
| `orthogroup_members.tsv` | 簇成员及对应的样本和基因编号 |
| `orthogroup_summary.tsv` | 成员数、检出样本数和估计状态汇总 |
| `unassigned_genes.tsv` | 未归组的特征 |
| `panaroo_samples.tsv` | 样本编号映射与归组计数 |

最终 TSV 具有同名英文 HTML 报告。浏览器启用 JavaScript 后可离线搜索、排序和分页。矩阵热图提供筛选和单元格定位。展开 **Panaroo summary statistics** 可查看原始统计。状态为 `not_detected` 时对应数值为 0，无法估计时显示 `NA`。

[下载三株示例报告和 TSV](docs/examples/ecoli-reports.zip)。解压后打开 `ecoli-reports/_summary/sample_summary.html`。示例包包含已有结果，运行分析需要另行准备输入数据。

## 断点恢复与常见问题

续跑时使用原清单、原输出目录和原参数，并加上 `--resume`。日志中的 `Reuse completed sample` 和 `Reuse batch summary` 表示复用了已完成的结果。新批次或独立矩阵任务应指定新的输出目录。

若找不到输入文件，先检查制表符、相对路径和文件权限。报告仅显示表头时，检查浏览器是否允许本地 JavaScript。复制报告时保留同目录文件，以便顶部导航和 SVG 链接正常工作。

## 原版参考资料

以下链接指向英文 README 中的完整原文，保留原始命令参数、参考表和文献。

- [参数说明](README.md#usage) · [运行与字段说明](README.md#running) · [原版教程](README.md#tutorial)
- [基因目录](README.md#amr-genes-2412-genes-in-ccne) · [支持的物种](README.md#supported-species-in-ccne-fast) · [物种代码和参考基因](README.md#species-codes-and-default-housekeeping-genes)
- [常见问题](README.md#qa) · [依赖及引用](README.md#dependencies) · [原版测试环境](README.md#test-environment)
- [新版批次流程](README.md#batch-assembly-and-genome-annotation) · [续跑与复用](README.md#restarting-and-reusing-intermediate-results) · [HTML 报告](README.md#offline-html-reports)

## 引用与许可

Jiang J, Chen L, Chen X, Li P, Xu X, Fowler VG, van Duin D, Wang M. 2022. Carbapenemase-Encoding Gene Copy Number Estimator (CCNE): a Tool for Carbapenemase Gene Copy Number Estimation. Microbiology Spectrum 10, e01000-22. [论文](https://doi.org/10.1128/spectrum.01000-22)

作者为复旦大学附属华山医院抗生素研究所 Jiang Jianping。联系邮箱为 jiangjianping@fudan.edu.cn。软件采用 [GPL v3](LICENSE) 许可。
