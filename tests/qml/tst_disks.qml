import QtQuick
import QtTest
import "../../plasmoids/com.viviatech.storage/contents/ui/disks.js" as Disks

// df's words as the disks a person knows (tests/test_meters.py runs it with qmltestrunner)
TestCase {
    name: "Disks"
    readonly property string head: "Filesystem     Type 1B-blocks Used Avail Mounted on\n"

    function test_a_disk_is_one_however_often_its_mounted() {
        const d = Disks.parse(head
            + "/dev/nvme0n1p2 btrfs 995907784704 831432278016 162185232384 /home\n"
            + "/dev/nvme0n1p2 btrfs 995907784704 831432278016 162185232384 /\n"
            + "/dev/nvme0n1p2 btrfs 995907784704 831432278016 162185232384 /var/log\n")
        compare(d.length, 1)
        compare(d[0].name, "System")
        compare(d[0].path, "/")
        compare(Math.round(d[0].percent), 84)
    }
    function test_only_disks_you_keep_things_on() {
        const d = Disks.parse(head
            + "devtmpfs devtmpfs 4194304 0 4194304 /dev\n"
            + "tmpfs tmpfs 7976845312 5864165376 2112679936 /tmp\n"
            + "/dev/nvme0n1p1 vfat 4286570496 1075367936 3211202560 /boot\n"
            + "/dev/loop3 squashfs 100 100 0 /snap/core\n"
            + "nas:/share nfs4 100000 50000 50000 /mnt/nas\n"
            + "/dev/sda1 ext4 502921060352 366054133760 136850149376 /mnt/storage\n"
            + "/dev/sdb1 exfat 64000000000 1000000000 63000000000 /run/media/me/My stick\n"
            + "/dev/nvme0n1p2 ext4 1000 100 900 /\n")
        compare(d.map(x => x.name).join(","), "System,My stick,Storage")
        compare(d[1].path, "/run/media/me/My stick")
        compare(Disks.fullest(d).name, "Storage")
    }
    function test_a_zfs_pool_is_one() {
        const d = Disks.parse(head + "rpool/ROOT/arch zfs 900 300 600 /\nrpool/data/home zfs 700 100 600 /home\n")
        compare(d.length, 1)
        compare(d[0].used, 300)
    }
    function test_nothing_to_say() {
        compare(Disks.parse("").length, 0)
        compare(Disks.parse(undefined).length, 0)
        compare(Disks.fullest([]), null)
    }
    function test_sizes() {
        compare(Disks.size(162185232384), "162 GB")
        compare(Disks.size(1500000000000), "1.5 TB")
        compare(Disks.size(2500000), "3 MB")
        compare(Disks.size(12), "12 B")
    }
}
