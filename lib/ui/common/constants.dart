import 'package:material_ui/material_ui.dart';

const String defaultStoreName = 'BeOnTopTileCache';
const String defaultUrlTemplate = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const String defaultUserAgentPackageName = 'com.simplebit.be_on_top';

const kblack = Color(0xFF000000);
const kblue = Color(0xFF018EDE);
const kblueBright = Color(0xFF03A9F4);
const kblueLight = Color(0xFF81D4FA);

const kbuttonTextStyle = TextStyle(fontSize: 16, fontWeight: FontWeight.w500);
const klinkTextStyle = TextStyle(fontSize: 13);

//Colours (PowerPoint - Master Colors)
const appbarColorBlau = Color(0xFF03A9F4);
const kPrimaryColorBlau = Color.fromRGBO(0, 130, 180, 1.0);
const kPrimaryColorBlau60 = Color.fromRGBO(80,170,205,0.6);
const kPrimaryColorBlau40 = Color.fromRGBO(145, 200, 220, 0.4);
const kPrimaryColorBlau20 = Color.fromRGBO(200, 225, 240, 1.0);
const kPrimaryColorClaimgrau = Color.fromRGBO(165, 165, 165, 1.0);
const kPrimaryColorGrau = Color.fromRGBO(196, 196, 196, 1.0);
const kPrimaryColorLichtGrau = Color.fromRGBO(227, 227, 227, 1.0);

const kSecondaryColorGruen = Color.fromRGBO(135, 210, 090, 1.0);
const kSecondaryColorHellGruen = Color.fromRGBO(215, 230, 180, 1.0);
const kSecondaryColorGelb = Color.fromRGBO(255, 210, 045, 1.0);
const kSecondaryColorHellGelb = Color.fromRGBO(250, 242, 177, 1.0);

const kPrimaryColorHellRot = Color.fromRGBO(255, 127, 127, 1.0);
const kPrimaryColorRot = Color.fromRGBO(255, 27, 15, 1.0);

const dividerColor = Color(0xFF80D8FF);
const noValue = '--';

enum AuthType {
  basic,
  jwt,
}

class Application {
  final String code;
  final String name;

  const Application._(this.code, this.name);

}