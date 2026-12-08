#!/bin/bash
# config_builtin.sh <kernel src> <out dir> [make args...]
# ACK 6.18 gki_defconfig + the PJA110 boot-critical native SM8550 drivers as =y.
# Stage A of the native-first route: no 5.15/vendor-driver ABI is involved.
set -e
C=$(cd "$1" && pwd); O=$2; shift 2
mkdir -p "$O"; O=$(cd "$O" && pwd)
M="make -C $C O=$O ARCH=arm64 LLVM=1 LLVM_IAS=1 KCPPFLAGS=-D__ANDROID_COMMON_KERNEL__ $*"
# ACK has gki_defconfig.  src/soc (a Kleaf driver tree) is no longer the host.
if [ -f "$C/arch/arm64/configs/gki_defconfig" ]; then
	DEFCONFIG=gki_defconfig
else
	DEFCONFIG=generic_vm_defconfig
fi
rm -f "$O/.config"
$M "$DEFCONFIG" > "$O/../builtin-config.log" 2>&1

# Parent selectors must be =y first.  A tristate child of a =m parent can only
# become m, which is why the v4 config reported missing symbols.
PARENTS="COMMON_CLK COMMON_CLK_QCOM QCOM_CLK_RPMH QCOM_GDSC QCOM_RPMHPD QCOM_RPMPD \
	PINCTRL PINCTRL_MSM \
	INTERCONNECT INTERCONNECT_QCOM QCOM_COMMAND_DB \
	GENERIC_PHY PHY_QCOM_QMP PHY_QCOM_QMP_UFS \
	SCSI SCSI_UFSHCD SCSI_UFSHCD_PLATFORM \
	IOMMU_SUPPORT IOMMU_IO_PGTABLE_LPAE \
	REGULATOR SPMI RPMSG RPMSG_QCOM_SMD QCOM_SMD \
	THERMAL THERMAL_OF QCOM_TZMEM NVMEM NVMEM_QCOM_QFPROM \
	MMC MMC_SDHCI MMC_SDHCI_PLTFM \
	USB_SUPPORT USB USB_DWC3 EXTCON \
	CPU_FREQ MAILBOX \
	QCOM_RPMH QCOM_SCM QCOM_SMEM QCOM_SOCINFO"

# Boot-critical native SM8550 set: GCC/DISPCC/TCSRCC, TLMM, RPMh interconnect,
# UFS + QMP PHY, SPMI/regulator, IOMMU, MMC and DWC3.  CAMCC/GPUCC/VIDEOCC are
# deliberately not enabled in stage A: their PJA110 clock ID maps differ from
# mainline, and they are not needed for the first kernel boot.
BUILTIN="ARCH_QCOM \
	SM_GCC_8550 SM_DISPCC_8550 SM_TCSRCC_8550 \
	PINCTRL_SM8550 PINCTRL_MSM \
	INTERCONNECT_QCOM_SM8550 \
	PHY_QCOM_QMP_UFS SCSI_UFS_QCOM ARM_SMMU \
	QCOM_RPMH REGULATOR_QCOM_RPMH SPMI_MSM_PMIC_ARB \
	QCOM_SCM QCOM_SMEM QCOM_SMD_RPM QCOM_SOCINFO QCOM_TSENS \
	QCOM_TZMEM_MODE_SHMBRIDGE ARM_QCOM_CPUFREQ_HW \
	MMC_SDHCI_MSM USB_DWC3 USB_DWC3_QCOM"

for c in $PARENTS $BUILTIN; do
	$C/scripts/config --file "$O/.config" -e "$c" || true
done
# UFS crypto/HPB are 5.15 code paths; they are not needed to mount /vendor and
# their 6.18 API changed (blk_ksm -> blk_crypto_profile).
$C/scripts/config --file "$O/.config" \
	-d SCSI_UFS_CRYPTO -d SCSI_UFS_HPB -d SCSI_UFS_FAULT_INJECTION \
	--set-str LOCALVERSION "-pja110.BUILTIN" -d LOCALVERSION_AUTO
$M olddefconfig >> "$O/../builtin-config.log" 2>&1

ok=0; total=0; missing=""
for c in $BUILTIN; do
	total=$((total + 1))
	v=$(sed -n "s/^CONFIG_$c=//p" "$O/.config" | head -1)
	if [ "$v" = "y" ]; then
		ok=$((ok + 1))
	else
		missing="$missing $c=${v:-n}"
	fi
done
echo "config_builtin: $ok/$total built-in options set"
[ -n "$missing" ] && echo "config_builtin: not y:$missing"
for c in $PARENTS; do
	v=$(sed -n "s/^CONFIG_$c=//p" "$O/.config" | head -1)
	printf '  parent %-28s = %s\n' "$c" "${v:-n}"
done
grep -q '^CONFIG_MODULES=y' "$O/.config" || { echo "config_builtin: CONFIG_MODULES is not y"; exit 1; }
grep -q '^CONFIG_SM_GCC_8550=y' "$O/.config" || { echo "config_builtin: SM_GCC_8550 did not take"; exit 1; }
grep -q '^CONFIG_SCSI_UFS_QCOM=y' "$O/.config" || { echo "config_builtin: SCSI_UFS_QCOM did not take"; exit 1; }
echo "config_builtin: ok"
