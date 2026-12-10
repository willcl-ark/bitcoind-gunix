# Guix time-machine toolchain and tool pins (contrib/guix/libexec/prelude.bash c5eee3336cc1).
{
  glibc = {
    version = "2.31";
    url = "https://sourceware.org/git/glibc.git";
    rev = "28eb5caf895ced5d895cb02757e109004a2d33e5";
    hash = "sha256-qNwcD7BCXzHJvKr9m8PuJ8qkQ74KjQczRx5XHViWWR0=";
  };

  linuxHeaders = {
    version = "6.1.166";
    url = "mirror://kernel/linux/kernel/v6.x/linux-6.1.166.tar.xz";
    hash = "sha256-gY38dCFY0Y9wpqvM13t+Q2bLfyaohof5Ta45Kp8IlEk=";
  };

  binutils246 = {
    version = "2.46.0";
    url = "mirror://gnu/binutils/binutils-2.46.0.tar.bz2";
    hash = "sha256-DzFSYyoqnOBm8glj6btAr3z4W5tsQJ7Ykv0GduhOzRI=";
  };

  binutils244 = {
    version = "2.44";
    url = "mirror://gnu/binutils/binutils-2.44.tar.bz2";
    hash = "sha256-9mOQpmH6oRfQD6suec8tydCXtCzClr8/hnfR57RS3Do=";
  };

  gawk = {
    version = "5.3.0";
    url = "mirror://gnu/gawk/gawk-5.3.0.tar.xz";
    sha256 = "02x97iyl9v84as4rkdrrkfk2j4vy4r3hpp3rkp3gh3qxs79id76a";
  };

  darwinSdk = {
    name = "darwin-sdk-xcode-26.1.1-17B100";
    url = "https://bitcoincore.org/depends-sources/sdks/Xcode-26.1.1-17B100-extracted-SDK-with-libcxx-headers.tar";
    sha256 = "9600fa93644df674ee916b5e2c8a6ba8dacf631996a65dc922d003b98b5ea3b1";
  };

  nsis = {
    version = "3.11";
    url = "https://prdownloads.sourceforge.net/nsis/nsis-3.11-src.tar.bz2";
    hash = "sha256-GecgYmduvcZ8EdwDK6gLl5zb/9OIbGCwS7RCzdQB/0s=";
  };

  osslsigncode = {
    version = "2.14";
    owner = "mtrojnar";
    repo = "osslsigncode";
    rev = "2.14";
    hash = "sha256-jAiGW6B3wxasESvpMRYxh0sWIPkV7L37owpwlNNlyxs=";
  };

  signapple = {
    version = "0.2.0-85bfcec";
    owner = "achow101";
    repo = "signapple";
    rev = "85bfcecc33d2773bc09bc318cec0614af2c8e287";
    hash = "sha256-z6OnIwgsONBpNRVZqpPf5QtQ+KET4gebwQNxiyiV2J8=";
  };

  elfesteem = {
    version = "0.1-2eb1e53";
    owner = "LRGH";
    repo = "elfesteem";
    rev = "2eb1e5384ff7a220fd1afacd4a0170acff54fe56";
    hash = "sha256-Jpfc5I7FmzVZymxeXNirVImKOc69TWGDRj8ESBm6ph8=";
  };

  certvalidator = {
    version = "0.1-a145bf25";
    owner = "achow101";
    repo = "certvalidator";
    rev = "a145bf25eb75a9f014b3e7678826132efbba6213";
    hash = "sha256-0yQGITuxvF75QOg+pY+k5tzKFvUeN3xpOmEUHfuZguM=";
  };
}
