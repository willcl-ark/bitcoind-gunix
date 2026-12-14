# Bitcoin Core release metadata: everything that changes on a release or RC bump.
let
  version = "32.2rc1";
in {
  inherit version;
  sourceDateEpoch = 1796929795;

  src = {
    url = "https://github.com/bitcoin/bitcoin/archive/refs/tags/v${version}.tar.gz";
    hash = "sha256-uE5W51wjRuNSLhZWraw7cjmZjPVsk8VDBktQKqUZtJE=";
  };

  # Recursive NAR hash of bitcoin/{depends,src/ipc/libmultiprocess}; stays
  # constant across releases/RCs when neither tree changes so all depends
  # derivations stay cached in /nix/store.
  dependsSrcHash = "sha256-Dwollx0m2xd69SJQsahulxYX2WNDbylDn+CQRXWCRLQ=";

  # Set to null when a target tag has no bitcoin-detached-sigs tag yet.
  detachedSigs = {
    url = "https://github.com/bitcoin-core/bitcoin-detached-sigs";
    rev = "d398bc380d4ffcc7a921931b450a55289c77d530"; # v32.2rc1
    hash = "sha256-rzG7CZRnoCYYAYDRbe+TbnIMBPwEWn23TbZmi/ICPIc=";
  };

  # Upstream depends/packages/*.mk + qt_details.mk source tarballs.
  # Each entry falls back to https://bitcoincore.org/depends-sources/.
  dependsSources = {
    boost = {
      urlPrefix = "https://github.com/boostorg/boost/releases/download/boost-1.91.0-1";
      file = "boost-1.91.0-1-cmake.tar.gz";
      sha256 = "8a82bd11a720c70923806c36ee5c26dbd2d630c1eaa1d8fad9a7bd5529908a26";
    };
    systemtap = {
      urlPrefix = "https://sourceware.org/ftp/systemtap/releases/";
      file = "systemtap-5.3.tar.gz";
      sha256 = "966a360fb73a4b65a8d0b51b389577b3c4f92a327e84aae58682103e8c65a69a";
    };
    sqlite = {
      urlPrefix = "https://sqlite.org/2025";
      file = "sqlite-autoconf-3500400.tar.gz";
      sha256 = "a3db587a1b92ee5ddac2f66b3edb41b26f9c867275782d46c3a088977d6a5b18";
    };
    zeromq = {
      urlPrefix = "https://github.com/zeromq/libzmq/releases/download/v4.3.5";
      file = "zeromq-4.3.5.tar.gz";
      sha256 = "6653ef5910f17954861fe72332e68b03ca6e4d9c7160eb3a8de5a5a913bfab43";
    };
    capnp = {
      urlPrefix = "https://capnproto.org";
      downloadFile = "capnproto-c++-1.5.0.tar.gz";
      file = "capnproto-cxx-1.5.0.tar.gz";
      sha256 = "77dbc13ca82d9c87ddb4581dd49559d45b63096433d3dadea08b7f31b360a5ba";
    };
    qtbase = {
      urlPrefix = "https://download.qt.io/archive/qt/6.8/6.8.4/submodules";
      file = "qtbase-everywhere-opensource-src-6.8.4.tar.xz";
      sha256 = "532dfbf3fa3cbc68fa37441ea9e81c5009da044eaecda78ffaeafd8bd125532f";
    };
    qttranslations = {
      urlPrefix = "https://download.qt.io/archive/qt/6.8/6.8.4/submodules";
      file = "qttranslations-everywhere-opensource-src-6.8.4.tar.xz";
      sha256 = "33b1fd1d75598cbf54da12263957f18292c9fb01e42fcc3ab9bd2f8ac79763b7";
    };
    qttools = {
      urlPrefix = "https://download.qt.io/archive/qt/6.8/6.8.4/submodules";
      file = "qttools-everywhere-opensource-src-6.8.4.tar.xz";
      sha256 = "c6030ea66d7be1ca7e3b40578beb35b0f4ff4014277d8e051d3219759f6ab399";
    };
    qt-top-cmakelists = {
      urlPrefix = "https://raw.githubusercontent.com/qt/qt5/refs/tags/v6.8.4-lts-lgpl";
      downloadFile = "CMakeLists.txt";
      file = "CMakeLists.txt-6.8.4";
      sha256 = "54e9a4e554da37792446dda4f52bc308407b01a34bcc3afbad58e4e0f71fac9b";
    };
    qt-top-ecmoptionaladdsubdirectory = {
      urlPrefix = "https://raw.githubusercontent.com/qt/qt5/refs/tags/v6.8.4-lts-lgpl/cmake";
      downloadFile = "ECMOptionalAddSubdirectory.cmake";
      file = "ECMOptionalAddSubdirectory.cmake-6.8.4";
      sha256 = "97ee8bbfcb0a4bdcc6c1af77e467a1da0c5b386c42be2aa97d840247af5f6f70";
    };
    qt-top-qttoplevelhelpers = {
      urlPrefix = "https://raw.githubusercontent.com/qt/qt5/refs/tags/v6.8.4-lts-lgpl/cmake";
      downloadFile = "QtTopLevelHelpers.cmake";
      file = "QtTopLevelHelpers.cmake-6.8.4";
      sha256 = "e11581b2101a6836ca991817d43d49e1f6016e4e672bbc3523eaa8b3eb3b64c2";
    };
    expat = {
      urlPrefix = "https://github.com/libexpat/libexpat/releases/download/R_2_7_3";
      file = "expat-2.7.3.tar.gz";
      sha256 = "821ac9710d2c073eaf13e1b1895a9c9aa66c1157a99635c639fbff65cdbdd732";
    };
    libxcb = {
      urlPrefix = "https://xcb.freedesktop.org/dist";
      file = "libxcb-1.17.0.tar.gz";
      sha256 = "2c69287424c9e2128cb47ffe92171e10417041ec2963bceafb65cb3fcf8f0b85";
    };
    xcb_proto = {
      urlPrefix = "https://xorg.freedesktop.org/archive/individual/proto";
      file = "xcb-proto-1.17.0.tar.gz";
      sha256 = "392d3c9690f8c8202a68fdb89c16fd55159ab8d65000a6da213f4a1576e97a16";
    };
    libXau = {
      urlPrefix = "https://xorg.freedesktop.org/releases/individual/lib";
      file = "libXau-1.0.12.tar.gz";
      sha256 = "2402dd938da4d0a332349ab3d3586606175e19cb32cb9fe013c19f1dc922dcee";
    };
    xproto = {
      urlPrefix = "https://xorg.freedesktop.org/releases/individual/proto";
      file = "xproto-7.0.31.tar.gz";
      sha256 = "6d755eaae27b45c5cc75529a12855fed5de5969b367ed05003944cf901ed43c7";
    };
    freetype = {
      urlPrefix = "https://download.savannah.gnu.org/releases/freetype";
      file = "freetype-2.11.1.tar.gz";
      sha256 = "f8db94d307e9c54961b39a1cc799a67d46681480696ed72ecf78d4473770f09b";
    };
    fontconfig = {
      urlPrefix = "https://www.freedesktop.org/software/fontconfig/release";
      file = "fontconfig-2.12.6.tar.gz";
      sha256 = "064b9ebf060c9e77011733ac9dc0e2ce92870b574cca2405e11f5353a683c334";
    };
    libxkbcommon = {
      urlPrefix = "https://xkbcommon.org/download";
      file = "libxkbcommon-0.8.4.tar.xz";
      sha256 = "60ddcff932b7fd352752d51a5c4f04f3d0403230a584df9a2e0d5ed87c486c8b";
    };
    libxcb_util = {
      urlPrefix = "https://xcb.freedesktop.org/dist";
      file = "xcb-util-0.4.1.tar.gz";
      sha256 = "21c6e720162858f15fe686cef833cf96a3e2a79875f84007d76f6d00417f593a";
    };
    libxcb_util_cursor = {
      urlPrefix = "https://xcb.freedesktop.org/dist";
      file = "xcb-util-cursor-0.1.6.tar.gz";
      sha256 = "eae38b2dfc5c529a886e507ef576b12d2a20aa1f149608e4853af760f31be60b";
    };
    libxcb_util_render = {
      urlPrefix = "https://xcb.freedesktop.org/dist";
      file = "xcb-util-renderutil-0.3.10.tar.gz";
      sha256 = "e04143c48e1644c5e074243fa293d88f99005b3c50d1d54358954404e635128a";
    };
    libxcb_util_keysyms = {
      urlPrefix = "https://xcb.freedesktop.org/dist";
      file = "xcb-util-keysyms-0.4.1.tar.gz";
      sha256 = "1fa21c0cea3060caee7612b6577c1730da470b88cbdf846fa4e3e0ff78948e54";
    };
    libxcb_util_image = {
      urlPrefix = "https://xcb.freedesktop.org/dist";
      file = "xcb-util-image-0.4.1.tar.gz";
      sha256 = "0ebd4cf809043fdeb4f980d58cdcf2b527035018924f8c14da76d1c81001293b";
    };
    libxcb_util_wm = {
      urlPrefix = "https://xcb.freedesktop.org/dist";
      file = "xcb-util-wm-0.4.2.tar.gz";
      sha256 = "dcecaaa535802fd57c84cceeff50c64efe7f2326bf752e16d2b77945649c8cd7";
    };
    qrencode = {
      urlPrefix = "https://fukuchi.org/works/qrencode";
      file = "qrencode-4.1.1.tar.gz";
      sha256 = "da448ed4f52aba6bcb0cd48cac0dd51b8692bccc4cd127431402fca6f8171e8e";
    };
  };
}
