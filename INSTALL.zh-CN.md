# CCNE 2.0 Linux 安装与配置

[English](INSTALL.en.md)

精简包面向 Linux x86_64，包含 `ccne-genome`、`ccne-matrix` 和核心可执行程序。请在最终安装目录解包。运行环境按需安装，数据库可以放在独立磁盘上，并在多个 CCNE 安装之间共享。

## 1. 选择组件

| 功能 | 所需组件 | 外置数据库 |
|---|---|---|
| Reads 质控、SPAdes 组装、Prodigal CDS 预测 | 核心包 | 无 |
| 逐基因拷贝数和可选的比对图 | 核心包 + `coverage` | 无 |
| Bakta 功能注释（程序默认） | 上述组件 + `bakta` | Bakta 6.0 Light |
| 染色体／质粒来源预测 | 当前分析所需组件 + `mob-suite` | MOB-suite 3.1.9 初始化数据库 |
| 同种菌株的同源基因拷贝数矩阵 | 当前分析所需组件 + `panaroo` | 无 |

系统需要 Perl 和 Bash。核心包单独运行 SPAdes 时需要 Python 3.8 或更新版本，安装 Bakta 组件后 SPAdes 可复用其 Python。现成运行包在安装完成后可直接使用，无需激活 Conda。精简包适用于新版全基因组流程。旧版 `ccne-acc`、`ccne-fast` 可在完整源码仓库中按其说明使用。

## 2. 安装核心与运行环境

将所需归档和同批次的 `SHA256SUMS` 放在同一个发布目录。下面的示例在该目录执行。

```bash
release="$PWD"
sha256sum -c --ignore-missing SHA256SUMS
core=(ccne-linux-x86_64-*.tar.gz)
tar -xzf "${core[0]}"
cd "${core[0]%.tar.gz}"
scripts/install-runtime.sh coverage "$release"
```

发布目录中应只有一份核心归档。安装脚本会按组件选取归档、核验 SHA-256、在 `binaries/linux/` 下解包、重定位并检查程序版本。用到以下功能时再安装对应组件。

```bash
scripts/install-runtime.sh bakta "$release"
scripts/install-runtime.sh mob-suite "$release"
scripts/install-runtime.sh panaroo "$release"
```

运行环境的重定位通常只需执行一次。移动 CCNE 时，可在新目录重解压核心包，然后在新路径重新安装所需组件。原有数据库目录可继续通过绝对路径使用。

## 3. 配置外置数据库

| 数据库 | 官方下载 | 默认目录 | 指定已有数据库 |
|---|---|---|---|
| Bakta 6.0 Light，用于本包的 Bakta 1.11.4 | [下载 db-light.tar.xz](https://zenodo.org/records/14916843/files/db-light.tar.xz?download=1) | `db/bakta/db-light/` | `--bakta-db /data/db/bakta/db-light` 或环境变量 `BAKTA_DB` |
| MOB-suite 3.1.9 兼容参考库 | [下载 data.tar.gz](https://zenodo.org/records/10304948/files/data.tar.gz?download=1) | `db/mob-suite/` | `--origin-db /data/db/mob-suite` |

安装对应的运行组件后，可直接用 `ccne-genome` 下载和初始化所需数据库。以下命令将数据库放到共享目录。

```bash
bin/ccne-genome --download-db bakta --db-root /data/db/ccne
bin/ccne-genome --download-db mob-suite --db-root /data/db/ccne
```

下载命令独立于样本分析。省略 `--db-root` 时写入 CCNE 安装目录下的 `db/`。自定义根目录中的布局仍为 `bakta/db-light/` 和 `mob-suite/`，分析时传入相同的 `--db-root` 即可识别。显式的 `--bakta-db`、`--origin-db` 优先于根目录，`BAKTA_DB` 也可覆盖 Bakta 的根目录设置。检测到完整数据库时会直接复用，下载和初始化都成功后才发布到目标目录。

使用上述共享根目录运行包含 Bakta 注释和来源预测的流程：

```bash
bin/ccne-genome --in samples.tsv --out results --db-root /data/db/ccne --predict-origin --cpus 4
```

**Bakta**。CCNE 调用 `bakta_db` 获取当前 Bakta 版本兼容的 Light 数据库。手动下载时，归档可用 `tar -xJf db-light.tar.xz -C db/bakta` 解压，数据库路径应指向包含 `version.json` 的目录。离线配置时可复制在联网机器上初始化好的整个目录。版本和初始化说明见 [Bakta 官方文档](https://github.com/oschwengers/bakta#database)。

**MOB-suite**。CCNE 调用 `mob_init` 下载原始数据库并建立本地索引。离线配置时可复制在联网机器上初始化好的整个目录，路径应包含 `status.txt`、`clusters.txt` 和 `taxa.sqlite`。初始化说明见 [MOB-suite 官方文档](https://github.com/phac-nml/mob-suite#databases)。

## 4. 运行示例

样本清单是无表头的 TSV，三列依次为样本 ID、R1、R2。可加第四列填写已有组装 FASTA。相对路径以清单所在目录为基准。

```text
sampleA	reads/sampleA_R1.fastq.gz	reads/sampleA_R2.fastq.gz
```

```bash
bin/ccne-genome --in samples.tsv --check-input
bin/ccne-genome --in samples.tsv --out results --annotator prodigal --cpus 4
```

以上示例需要核心包和 `coverage`，无需数据库。只做组装和基因预测时，可用 `--annotation-only --annotator prodigal`，也无需安装 `coverage`。

使用 Bakta、来源预测或同源基因矩阵时，可分别按需使用 `--bakta-db`、`--predict-origin --origin-db`、`--orthogroup-matrix`。矩阵要求清单中至少有两个同种菌株。输出及续跑参数见 `bin/ccne-genome --help`。

每份最终 TSV 报告都有同名 HTML 页面，包含单样本报告、批次汇总和同源基因矩阵。用浏览器打开即可离线搜索、排序和翻页。比对图索引页面可打开同目录的 SVG 文件。

## 5. 从源码重建发行包

仓库维护者可在已安装运行组件归档的源码目录执行 `scripts/build-linux-release.sh /path/to/new-release`。脚本从 Git 提交生成精简核心包，并将现成运行环境归档及校验文件置于同一发布目录。各组件的上游版本和可复现环境清单在 `binaries/linux/`。
