import 'package:flutter/material.dart';

//Colours (PowerPoint - Master Colors)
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

enum AuthType {
  basic,
  jwt,
}

class Application {
  final String code;
  final String name;

  const Application._(this.code, this.name);

  static const bdk = Application._('bdk', 'Bunddatenkontrolle');
  static const aps = Application._('aps', 'Prüfschritte');
  static const zlv = Application._('zlv', 'Zinkmedienverwaltung');
  static const prb = Application._('prb', 'Proben');
  static const ntz = Application._('ntz', 'Notizen');
  static const iqb = Application._('iqb', 'IQ Band');
  static const isp = Application._('isp', 'Bandinspektion');
  static const hga = Application._('hga', 'HGA Störungen');
  static const lfv = Application._('lfv', 'Lackfassverwaltung');
  static const was = Application._('was', 'Wäschemanagement');
  static const znk = Application._('znk', 'ZLV Zinkscanner');
  static const dql = Application._('dql', 'DigiQL');
}