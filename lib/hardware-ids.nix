# lib/hardware-ids.nix
#
# Single source of truth for all hardware-specific identifiers.
# Every value marked REPLACE_ME must be filled before deployment.
#
# Obtain values on the target machine:
#   EFI partition UUID:  blkid -s UUID -o value /dev/nvme0n1p1
#   LUKS UUID:           cryptsetup luksUUID /dev/nvme0n1p2
#   HDD UUID:            blkid -s UUID -o value /dev/sda1
#   USB key by-id path:  ls -la /dev/disk/by-id/ | grep -v '\-part' | grep usb
#
# The USB key path (byId.usbKey) must include the full /dev/disk/by-id/ prefix.
# It is used verbatim as the LUKS keyFile — do not interpolate it inside
# another prefix, or you will produce an invalid double-prefix path.

{
  uuids = {
    # Sabrent NVMe 512GB — sole system disk for Ouroboros v2
    efiPartition  = "66A9-9C8D";
    luksRootNvme  = "0c73acab-0fd9-47d0-a087-82429e003ef0";

    # Samsung 990 Pro 1TB — optional data disk; transitional until Qubes migration
    # Set to empty string and comment out the cryptdata block in filesystem.nix
    # if this disk is not enrolled or not available at this stage.
    # luksSamsungData = "REPLACE_ME-LUKS-SAMSUNG-UUID";

    # HDD 2TB — cold storage, XFS, mounted nofail
    hddStorage = "5126b8c1-ba66-4974-8453-d50e624e9a62";
  };

  byId = {
    # Full /dev/disk/by-id/ path for the USB hardware key.
    usbKey = "/dev/disk/by-id/usb-VendorCo_ProductCode_6984951167393631269-0:0";
  };
}
