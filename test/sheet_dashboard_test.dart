import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/sheet/sheet_chart.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/xlsx_io.dart';

/// Erfundene Mappe: Diagramme mit Daten eines anderen Blatts, Datenbalken,
/// Tabellenformat und Matrixrechnung in SUMMENPRODUKT.
const _file =
    'UEsDBBQAAAAIAJyanF1Gx01IlwAAAM0AAAAQAAAAZG9jUHJvcHMvYXBwLnhtbE2PTQvCMBBE/0ro3aS16EFiQdSj6Ml7TDc2kGSX'
    'ZIX476WCH7cZhvdg9CUjQWYPRdQYUtk2EzNtlCp2gmiKRIJUY3CYo+EiMd8VOuctHNA+IiRWy7ZdK6gMaYRxQV9hM+gdUfDWsMc0'
    'nLzNWNCxOFYLQewxkmF/CyCUOBMketYgetnJlVb/4Gy5Qi5z7mX3Hj9dq9+B4QVQSwMEFAAAAAgAnJqcXZXqEA/vAAAAKwIAABEA'
    'AABkb2NQcm9wcy9jb3JlLnhtbM2SwUoDMRCGX6XkvjtJilXDNhdLTwqCBcVbSKZtcLMJychu3152bbeIPoDXmZ/v/wamsUnZmPE5'
    'x4SZPJbFENquKJvW7EiUFECxRwym1DFhN4R2H3MwVOqYD5CM/TAHBMn5CgKScYYMjMAqzUSmG2eVzWgo5jPe2RmfPnM7wZwFbDFg'
    'RwVELYDpsTGdhraBK2CEEeZQvgfoZuI0/RM7bYCdk0Pxc6rv+7pfTjnJuYC3p8eX6dzKd4VMZ5EthuIVnRKu2aX5dfmw2W2Zllyu'
    'KiErebcT90pydXP7Prr+8LsKh+j83v9j44ugbuDXX+gvUEsDBBQAAAAIAJyanF2ZXJwjDwYAAJwnAAATAAAAeGwvdGhlbWUvdGhl'
    'bWUxLnhtbO1aXXObOBR9z6/QaGf2bWsw4NhpSCf+anebtJnE250+XmMZ1AiJEXIS//sdge0gwNjtOpt0N34IQdI5956rK12Effru'
    'IWbojsiUCu5j+42F350dncKJikhM0EPMeHoCPo6USk5arTSISAzpG5EQ/hCzuZAxqPSNkGFrJuGe8jBmrbZldVoxUI4Rh5j4+PN8'
    'TgOCJpoSnx0htOYfMRITrlLdlrUGTN4EmeUiEuf92YjZrb2+y+7TZTpgEt0B8/E95TNxPyEPCiMGqRow6WMr++DWhqNlkJzCCVO7'
    'KAt04+xj0hUIMg/bJp0Mpxs+e+z2jodlb9qGNw3w0Wg0GNll60U4BAHhZUFFCnfctfslD0qgDU2DJwPLs9xamqo3znaaXr/f93p1'
    'NE6Fxt1O07U67nm7jsat0HgNsemfDwadOhqvQtPZTjM+7nXcWppOgSZilN9uJ9FZW040A3IKJ3PBPjSzdC3L6pay30Tpls2y2yzE'
    'ueBqx0qM4ZuQY8GVYZ2BohypZULmEBAfDyCeSgqPHmSjCBSGlPqCdHufdgulgaSJ8vEfCXBcGPvrLw/jcXv4Nrs6zluU/2PpBsfq'
    'u6vrcX4dOPn1fPy2ycgH4GHJSL83tDV2cOxamZHzwSgz0vdsbxdZWiLz+t2+xrpjz9mFVSVsx+tndo+HuchOxxrpa+986DZynUuY'
    'FrkmNCYp+kTu0bWIgTe6QabyB6GTCKgBhUjE5cwwECMVGYhPS2CNgD4xZ+uLpHzWiHi/+GbouYnkQtEmxMcoNhCXQrC+kM3aP2o3'
    'itoXPNzhl1wUAdcAd41uDUq5NVokEYkrK8/ERMSQcsWAKwgJJwrpPnFLSBP+K6XG/FzSQIpUzBX6SlEfaHMgJ3Sq6tEfaAwMlo2+'
    'TyIwInr5BfUFazQ4JHcmBHgIrNEIYcYsvIeFgrhZFcSsCLkAFTUKuVnKwJi4VEngIWECjWYkTRvBn+XSkPQRGN2RWZdsGZsQqeht'
    'I+QChChChuJ2EEGcNOuiPCqCfk9vhWCAroRq9k+Ya1jfC0aB786oL5SoH9yc/qRhVJ+MumchzRJaqX26HlK+Vz1kdCrLKl7r4Yuq'
    'h+eSNu8L5Sq4E/AfrX1DWPArwqPX0vda+l5L30sqfTt3pO8seGZxy4+R6yPi46kx3nVonFPGbtSSkYvUrJOpYHQ2pow9tubtGd/m'
    'PJtEAyYNWa1a7CmchBKyRiSF+ouq6CaChPjYxiULYWr4smlFiUh9bGGza7tT5XH5ay7KVT7IM19DmXygLsUsH+dY9QMzoWu7JXdb'
    '2t+tEhxt+lAynOPnkmHnjAfSYXt76tgyb9+lI28ppZl+OKQcAQ99bHfauTqUBsDITKdpKcnX6fzycjyNYEZWSW7vF1XbOXR2dP95'
    'chR09Jzn0nGILC8KcfcVUr8enjrNrV1pnlWamqKhaXltJWEc3fu457U9jAJIfDxnoDAK4mTm41QXWGAh93GgZHmZ1Bah/YNfCv2W'
    'iJYCb9UN2xr2LeUuo01kqoaQRjlxNqocXcZrQtX2XD0lTxur1lOrcLr2z6oiv6vJcDKfk0DVZnmhq2Q676nb78VCEXkTze7RlC3k'
    'Ncx87ObLcUZT5eP2+kb62HNXK9WsLPU7U/l7i5oNLP/mhCURrOpqd/t+k9NVV8TG//Is1Eh+bC7F6Kli5/yLsWvYq19j97yxW+0d'
    'hBNnVglEADGRgPTm4GMhVSRCCUlEg7EUXNVJlEIhBkoHADH9Db2ODLkrFc61Pzl/xSyjYaSuaYgkDX2sIknIlVrF+/us2u3ax/ps'
    'A1sZqeyQ1VjoCCU14ZmSO8ImejPv6GnCKFoXp+q+a+C3JGyp2dxbp+H4f3sWdfc9ix7i8GNIcA95hnObznCFB7Hec6k98MN8e89p'
    'a3tP+DCfgIqQ/uPjgMqAEVyRr5/XJ+KaBAptXnwg5ePfuqutfdM49bHdrarStrWJn+UE/JiSNWJqp+hlvh4p5NqWg2011w4h5Aly'
    'zatJtZr1vV+m6ba6epEdTuPCW1DdUPllm34Cmn4jgRqSOSyYSlurVvKgJAzWv725SFXr7GjDcHb0N1BLAwQUAAAACACcmpxd/c5o'
    'BD8BAAAwAgAAGAAAAHhsL3dvcmtzaGVldHMvc2hlZXQxLnhtbI1S0U7DMAz8lSgfsHRIA1S1lcYmxB6QqiHgOWvcNloSF8ej4+9R'
    '2m3ikbez5bv4fClGpGPsAVicvQuxlD3zkCsVmx68jgscIJy9a5G85rhA6lQcCLSZSN6puyy7V17bIKti6tVUFXhiZwPUJOLJe00/'
    'T+BwLOVSXht72/WcGqoqBt3BG/D7UJOqCnVTMdZDiBaDIGhLuV7m62l+GviwMMY/WCQnB8RjKnamlFlaCBw0nBR0w/YbNuBcEpIi'
    'fl005e3JRPyLr+rPk/eaxEFH2KD7tIb7Uj5KYaDVJ8d7HF/g4md1W3CrWV/lZpx8vmrqbIjCQculzBYPKylo5s4F4zDd6YDM6CfY'
    'gzZAaWAlRYvI10JVhSE92tDN6eX0n/ywbW0DW2xOHgLPARI4ne4UeztEKSi3ppS0M/N5bp+k+gVQSwMEFAAAAAgAnJqcXVDfe8I/'
    'AQAAKQUAABgAAAB4bC9kcmF3aW5ncy9kcmF3aW5nMS54bWztVNtqAyEQ/RXxA+Jm6YUus0LI0tKXNL8grkbByzKaZPv3xew+JCmF'
    'EkrpQ32Zcxjn6IwH4Zg6JKN3IbXU5Dw0jCVplBdpEQcVRu90RC9yWkTcsR7F0Yadd6yuqgeWBlSiT0ap3E0ZyiEGtVbOrYI0ETlo'
    'jJ6DjI4vgZVQ8JvWvDrRggDjsWRLKHjOzgjYJKHGTOTY0vu7qixK5HtL68eJMA47FIOx8hmFVxzC4eWMb5GD3By2SGzf0iUlQXjV'
    '0rURmMmyVMvNVQHjwD6LjBo94yCa+bRpdI24YXhe2EDPpDqRBdmjvUFKlj4oB9mc0HwpebPSLIDfEYhaW6m6KPdehTypoHIi2xiS'
    'sUOiBJsydXztT5NmFx2fcw7s8hGlsyrksq3UXRnrS589/RWf1Zc+q/999ks+q3/SZ6x8kfwDUEsDBBQAAAAIAJyanF0wuwbIlAAA'
    'AHYBAAAjAAAAeGwvZHJhd2luZ3MvX3JlbHMvZHJhd2luZzEueG1sLnJlbHPF0D0Kg0AQhuGrLHMARy1SBLVKYxu8wLCOrmT/2J3A'
    '5vYhJIVCinRp54OHl+mubEm24LPZYlbFWZ97MCLxjJi1YUe5CpF9cXYJyZHkKqQVI+kbrYxtXZ8w7Q0Yur2ppkfkX8SwLJvmS9B3'
    'x16+wKgNJQE1UVpZesBi36fP0lTFWVDj3EMa5wbwXyHtIaR9heDhzcMTUEsDBBQAAAAIAJyanF139yKFjQAAAPMAAAAjAAAAeGwv'
    'd29ya3NoZWV0cy9fcmVscy9zaGVldDEueG1sLnJlbHONz00KwjAQhuGrhDlAp3XhQpqu3HQrvcCQTtJg/khSjLd3pVRw4fZ74YFv'
    'vLGjamMom01FNO9CkbDVmi6IRW3sqXQxcWje6Zg91dLFbDCRupNhPPX9GfPRgGk8mmJ5Jv5HjFpbxdeods+h/oBxzfSwwYBYKBuu'
    'ErC59/ipQ9e8AzGvEvK8DoDTiF8fpxdQSwMEFAAAAAgAnJqcXZPuj2GfAgAAzQYAABgAAAB4bC93b3Jrc2hlZXRzL3NoZWV0Mi54'
    'bWyVlW1v2jAQx7+KZU0VbFMdIHQVTSLxILa+qIZg3V6b5JJYtePMPqDdp5+cQBZaMm2vcr67/51/lnMODto82RwAybOShQ1pjlhO'
    'GLNxDorba11C8axkqo3iaK+1yZgtDfCkEinJhp53wxQXBY2CyrcyUaB3KEUBK0PsTiluXmYg9SGkA3pyrEWWo3OwKCh5BhvAx3Jl'
    'WBSwpkoiFBRW6IIYSEM6HUyWvsuvEr4LONiWTRzJVusnt7hPQuq5DYGEGF0FHqPYwxykdIUosT+PNWnT0gnb9qn6smJfGbLlFuZa'
    '/hAJ5iG9pSSBlO8krvXhCxx5xs0GFxx5FBh9IMZxRkHsDNcbQyoKdz4bNDQKhI0CjD7DVgAGDKOAOQ+Lj4pZl2Ja/OK5vKCYdyke'
    'oMjggmDRJdjslLokWHYJelMpoX+uYEYfmoMYNgcx7MKSZc4vnUMtcPdsHw0Ctm8Tt2PD89jiTOd559Gl21AabR4fVuuvi8f5t15v'
    'OpxM/SuJd1cZ3lHaf390he+W7wb9Dz33CWlNSvsuyet/XAwnC78fsNR1aVqcoY8a9FEH+gzwIvmom27ejo1ekZ/F3pCP/ovcr8n9'
    '1+R/Z/YbZr/r3nOlLkL73WDzdsx/Bd2ODd9Ad23j7dHXHKz1L8e6SISbJlzWMwFFkZ0mSXUBHG263kkg+FJCSBOOfMYNJaUR2gh8'
    'qSfB0e2S9/qYqkThRkfbw58rj5baEJNtQ+p54+ntdH5TzaymCKtbOuPSBuv5+sBNJgpLJKQYUu/605gSU8+seoG6rObzViNqVZk5'
    '8ASMSxhTkmqNpwWLAuRbCStu0JJY7wqswRpv/ZpMzL+8JzpNRQwLHe8UFFg/KAYkdyA2F6WlxExEElJzn9Tj+k/zKGDNCxb9BlBL'
    'AwQUAAAACACcmpxd+hEfWd8AAACZAQAAFAAAAHhsL3RhYmxlcy90YWJsZTEueG1sbc9NbsIwEAXgq1g+ACZp1AVKIiFQEQu6IL2A'
    'wRNsyWNb9liBnr5qSiKo2D59b35qkicLzKiGF5w5idBwKjhTJgUrb59zEKFv+LpYbSvONEgF8eiHjc+OxuYVrUsN10RhJUQ6a0CZ'
    'Fj6Au6LtfURJaeHjRaQQQaqkAQitKJfLd4HSON7WMpP/MJYgPi4TbT2euPE2o0vs/Ley4k/58wM7OBmgf9WRlBNZu2+p7SvyNpED'
    'uAu8EtUkuow4CvF44r3Q0c3C3vX+jr/m8ADKZCw5S9oPRz90FE2A9PvAPKv9AVBLAwQUAAAACACcmpxdi+4LP4wAAADtAAAAIwAA'
    'AHhsL3dvcmtzaGVldHMvX3JlbHMvc2hlZXQyLnhtbC5yZWxzjc87DsIwEEXRrVizAE9CQYGSVDRpUTYwOOMkwj/ZE8nsngKKIFHQ'
    'visd6XU3diRbDGXdUlHVu1B6WEXSBbGYlT0VHROH6p2N2ZMUHfOCicyDFsZT05wxHw0YuqOppmfif8Ro7Wb4Gs3uOcgPGIXujkFN'
    'lBeWHrC69/Qpra7egRrnHvI4t4BDh1/vhhdQSwMEFAAAAAgAnJqcXSCdBGWaAQAA/wMAABQAAAB4bC9jaGFydHMvY2hhcnQxLnht'
    'bK2TwW7bMAyGX6U1AvS0Ki26HQJVgDsDRQ9Fi21Yz4wtO1okSiDlzHv7QZLTtMu2Q9GTIP78yY8iJNsNUPwaoNUnk7PI19UmxrAS'
    'gtuNdsDnPmicnO09OYh87mkQHcFPg4Oz4nK5/CRyiUrJfCoZrI81aVByDfS5xNZAjaGTHdjrqvW2EkoO5MdgcJiDduSoSXdJYk1K'
    'mm4q0jKFPHWaXtzjpCRH+qJ7JXt1Vo/84UlTHHE4O20upOiVFHtd5OTwSErCymKZcwVvmNSBwSpVCcSxAd4UIvbWZHCR6qfOuVkL'
    'UUkc3V8hF/XicrWoF1eFdZ8msmkH9j/OJjmbI2c2ifx2A4Qn08UZ7+JjfjKY7ro5cHTPAXHYVwuxno4t3II1OKR1GI0RovFYdGfw'
    'HqZc5TkJpkfPRc4bd/DD0zfTbu+BtiWOHnWWDP5Laskz19MrUru2D33POr7mn6l3YP+Efy/6WzKdNaj5vcbJPWdgcfg5Vg8au/35'
    'DEI5fS+m9O+GH9D+mssluTMcbizgluvZNUAoz1N2Kw5fXv0GUEsDBBQAAAAIAJyanF33VZPINQEAAHECAAAUAAAAeGwvY2hhcnRz'
    'L2NoYXJ0Mi54bWydkk1rwzAMhv9KFwI9rWrL2CG4hqS7r6ywnUXiJGaObSSna/frR5yElm3ssJOwpEdfr0XZIoWjx1Itzp2xvEva'
    'EHwGwGWrOuSV88qeO1M76jDwylEDFeGHtk1nYLteP0IskUgRrRTeuJCTQikq1zet7cN+DJyQLntnHPHihGaXbBKQghVJoavz6FoP'
    'LkeVopt3OEvBgV5ULUUtl3nP92+KQm+b5V2xEVBLAXMcYrI/kBSYGTvulOE/tupQ22So4onDE3I7TsTO6GqYCob6Q+fYrMQghe27'
    'X4dM83SbpXn6MM46p0GETmj+IIuBLH6QEYJ4u1oTh6PRpcptc3O11hl11J9qunX0wTdF4KqVUY2y1WwPbtKIIjYHh/RXzc/WXG4k'
    'rDT7wqB953yiGvSRm34EXD+Z/AJQSwMEFAAAAAgAnJqcXXzzo9xXAgAA9gkAAA0AAAB4bC9zdHlsZXMueG1s3VbbitswEP0Vow9Y'
    'JTE1UZH10ECg0JaF3Ye+KrGcCHRxJXlJ+vVlLCdpdjULS99qEzSaozN3o/CYzkY9HZVK1ckaF1tyTGn4TGncH5WV8cEPyp2s6X2w'
    'MsUHHw40DkHJLgLJGrpaLBpqpXZEcDfarU2x2vvRpZYsCBW89+6mWZKsENxJq6oXaVqykUbvgp7OSqvNOatXoNh740OVjsoqIFPB'
    '4+8ML/MOopztWO18ACXNHqYlCt5rY64BrEhWCD7IlFRwW23MxJmUb6Bqlp/Pg2rJIcjzcvWJ3AjTEgXf+dCpcJdnVgluVJ+o4EEf'
    'jrAmP1AAU/KWCt5pefBOTjFcGLMQBd8rY56gRT/7O9unvsq1/tpBmStI9SJqY2Yxm8kbsP+3tWz7n81Wg37x6cuYknfT/tfok3oM'
    'qtenaX/q7/1fXU+B3Hm/aisYjpb8gJkzNxPVbtQmaTfvjrrrlHuTWxQ8yZ1R9/YXpOpUL0eTnq9gS27yd9Xp0bLrqUdIaz51k79B'
    'D5fNdTKj4Np16qS6zbwNh90kVuGwa8lifoDwGtlOTxnBOBkrI4BhfrAIME5mYX7+p3zWaD4Zw2JbF5E1ylmjnMwqIZvpxfyUOYwx'
    'Vs6UsbpuGqyim00xgg1Wt6aBX9kaFhswMD/g6WO1xruNT8j7c4D19L0JwTLFJxHLFK81IOW6AYOxcrcxP8DAuoDNDvgv+4GZKnPq'
    'GrqKxYZ9wTjCGIbALJZntGmQ6jTwlvuDfSV1zVgZAawcQV1jCHyNOIJFADFgSF1P9+Cr+4he7il6+6cn/gBQSwMEFAAAAAgAnJqc'
    'XZeKuxzAAAAAEwIAAAsAAABfcmVscy8ucmVsc53SS2oDMQyA4asM3neUptBFyGTVTXal5AKqrXkwtiVklbq3D8kmmdAX2YufT0Lb'
    'N4poE+cyTlKammIunRvNZANQ/EgJS8tCuabYsya00rIOIOhnHAjWq9Uz6HXD7bbXzebwJfSfIvf95OmF/UeibN+EbyZcc0AdyDpX'
    'I3yyzu/Mc1tTdM0+dE734dHBnZaft4NEhgENwbPSgygLqU1ULpzA/lVZynliAVrfDfr7OFSNcqDwOwlFFqKnkwgWP7A7AlBLAwQU'
    'AAAACACcmpxdhv+0PlMBAAC4AgAADwAAAHhsL3dvcmtib29rLnhtbLWS3WrkMAyFXyX4vuN02A50SALLlm0HSlu2f9eKo0xEbSvI'
    'Sqft05ckhA4sLHvTK1lHRpzzoeLA8lIzv2RvwcdUmk6131qbXIcB0op7jG/BtywBNK1Y9jb1gtCkDlGDt+s839gAFE1VLLvuxB43'
    'rOiUONqqGIUnwkP6mo9t9kqJavKk76WZ3h5NFihSoA9sSpObLHV8uGKhD44K/t4Je1+a03nwhKLk/pLvR5MPUKdJUaj/gBKXZpPn'
    'JmtJkk4/pv3glF7xAeq5G5R/k1eUC1C8FB56ivtxja0KexRj4rDUGeJW/gcjty05vGA3BIw6cxT0o8GYOuqTySIELM0j1iiJXKdj'
    'KETdNXNABcUjXLKlpjSyayaP3+fn55BOnlF0iPsjQ+t/GFpP0BZSDbYUsbmBgMlWhQPv7iQbyxRs/ePs9Nxk7eD9L/DuNl4zNAv4'
    '5WiqT1BLAwQUAAAACACcmpxdjfcsWrQAAACJAgAAGgAAAHhsL19yZWxzL3dvcmtib29rLnhtbC5yZWxzxZIxDoMwDEWvgnIADLTq'
    'UEGnLqwVF4jAEERCothV4fZVYYBIHbqgTtb38P6T7PyBWnJvR1K9o2gyeqRCKGZ3BaBaoZEUW4fjZHRrvZFMsfUdOFkPskPIkuQC'
    'fs8Qt3zPjKrZ4S9E27Z9jXdbPw2O/AUML+sHUogsokr6DrkQMOltTbCMNJ6MFlHZFMKXTSrg30JZIJQdKEQ8a6TNZs1B/enAelZo'
    'cGtf4roMb3L+OEDwebc3UEsDBBQAAAAIAJyanF11pTcOTQEAAEcGAAATAAAAW0NvbnRlbnRfVHlwZXNdLnhtbMWVz27CMAzGX6Xq'
    'FZEwDjtMlMvYdeOwFwiJSyPyT7aB8vZTW0DaxMqqIu0SR4rz/Wx/UrL4PCWgrPYuUJFXzOlFStIVeEUiJgi1d2VEr5hExK1MSu/U'
    'FuR8NnuWOgaGwFNuNPLlYgWl2jvO3mqGQDaGIkdwlGevXWLDKnKVkrNasY1BHoL5QZmeCQLBtTlU2UST2rtc3iQ0J78Dzvc+DoBo'
    'DWRrhfyuPBS5rJ0kPjkg0S9xo8ZYllaDiXrvIbCghKAMVQDsnehEJ/1krsBDtz6N5rcyfUAT9RpjIqkjwnDcxZLm9jRhTIBs+1u8'
    'ElVKo/uDxm0D5o/s2sljxF3rB8k2jJ/xd4+v+nfqMKiONmzpshlfx1loYP/zf+qf1cYBdeHRHrSid/i6UsjUhYfN3jvRCg5gj5//'
    'MHbjzybG3aOftiYKr2y48GX7fyy/AFBLAQIUAxQAAAAIAJyanF1Gx01IlwAAAM0AAAAQAAAAAAAAAAAAAACAAQAAAABkb2NQcm9w'
    'cy9hcHAueG1sUEsBAhQDFAAAAAgAnJqcXZXqEA/vAAAAKwIAABEAAAAAAAAAAAAAAIABxQAAAGRvY1Byb3BzL2NvcmUueG1sUEsB'
    'AhQDFAAAAAgAnJqcXZlcnCMPBgAAnCcAABMAAAAAAAAAAAAAAIAB4wEAAHhsL3RoZW1lL3RoZW1lMS54bWxQSwECFAMUAAAACACc'
    'mpxd/c5oBD8BAAAwAgAAGAAAAAAAAAAAAAAAgIEjCAAAeGwvd29ya3NoZWV0cy9zaGVldDEueG1sUEsBAhQDFAAAAAgAnJqcXVDf'
    'e8I/AQAAKQUAABgAAAAAAAAAAAAAAIABmAkAAHhsL2RyYXdpbmdzL2RyYXdpbmcxLnhtbFBLAQIUAxQAAAAIAJyanF0wuwbIlAAA'
    'AHYBAAAjAAAAAAAAAAAAAACAAQ0LAAB4bC9kcmF3aW5ncy9fcmVscy9kcmF3aW5nMS54bWwucmVsc1BLAQIUAxQAAAAIAJyanF13'
    '9yKFjQAAAPMAAAAjAAAAAAAAAAAAAACAAeILAAB4bC93b3Jrc2hlZXRzL19yZWxzL3NoZWV0MS54bWwucmVsc1BLAQIUAxQAAAAI'
    'AJyanF2T7o9hnwIAAM0GAAAYAAAAAAAAAAAAAACAgbAMAAB4bC93b3Jrc2hlZXRzL3NoZWV0Mi54bWxQSwECFAMUAAAACACcmpxd'
    '+hEfWd8AAACZAQAAFAAAAAAAAAAAAAAAgAGFDwAAeGwvdGFibGVzL3RhYmxlMS54bWxQSwECFAMUAAAACACcmpxdi+4LP4wAAADt'
    'AAAAIwAAAAAAAAAAAAAAgAGWEAAAeGwvd29ya3NoZWV0cy9fcmVscy9zaGVldDIueG1sLnJlbHNQSwECFAMUAAAACACcmpxdIJ0E'
    'ZZoBAAD/AwAAFAAAAAAAAAAAAAAAgAFjEQAAeGwvY2hhcnRzL2NoYXJ0MS54bWxQSwECFAMUAAAACACcmpxd91WTyDUBAABxAgAA'
    'FAAAAAAAAAAAAAAAgAEvEwAAeGwvY2hhcnRzL2NoYXJ0Mi54bWxQSwECFAMUAAAACACcmpxdfPOj3FcCAAD2CQAADQAAAAAAAAAA'
    'AAAAgAGWFAAAeGwvc3R5bGVzLnhtbFBLAQIUAxQAAAAIAJyanF2XirscwAAAABMCAAALAAAAAAAAAAAAAACAARgXAABfcmVscy8u'
    'cmVsc1BLAQIUAxQAAAAIAJyanF2G/7Q+UwEAALgCAAAPAAAAAAAAAAAAAACAAQEYAAB4bC93b3JrYm9vay54bWxQSwECFAMUAAAA'
    'CACcmpxdjfcsWrQAAACJAgAAGgAAAAAAAAAAAAAAgAGBGQAAeGwvX3JlbHMvd29ya2Jvb2sueG1sLnJlbHNQSwECFAMUAAAACACc'
    'mpxddaU3Dk0BAABHBgAAEwAAAAAAAAAAAAAAgAFtGgAAW0NvbnRlbnRfVHlwZXNdLnhtbFBLBQYAAAAAEQARAIMEAADrGwAAAAA=';

String _show(Workbook w, int si, String ref) {
  final r = parseCellRef(ref)!;
  return w.displayAt(si, r.col, r.row);
}

void _check(Workbook wb) {
  expect(_show(wb, 1, 'F2'), '600');
  expect(_show(wb, 1, 'F3'), '1');

  final charts = wb.sheets[0].charts;
  expect(charts.length, 2);
  expect(charts[0].src, 'Aus-Wertung');
  final bars = buildChartData(wb, 0, charts[0]);
  expect(bars.cats, ['Alpha', 'Beta', 'Gamma']);
  expect(bars.names, ['Summe']);
  expect(bars.series.single, [100.0, 300.0, 200.0]);
  expect(charts[1].hole, isTrue);
  expect(buildChartData(wb, 0, charts[1]).series.single, [1.0, 2.0, 3.0]);

  // Datenbalken: kleinster Wert kurz, größter lang.
  expect(wb.condAt(1, 3, 1)!.bar, closeTo(0.1, 0.001));
  expect(wb.condAt(1, 3, 2)!.bar, closeTo(0.9, 0.001));
}

void main() {
  test('Mappe mit Auswertungsblatt kommt vollständig an', () {
    final result = XlsxImport.parse(base64.decode(_file));
    final wb = result.workbook;
    _check(wb);
    expect(result.notes.where((n) => n.contains('nicht')), isEmpty);
    // Tabellenformat: Kopfzeile gefüllt und weiß, erste Datenzeile gestreift.
    expect(wb.sheets[1].at(0, 0)!.style.fill, isNotNull);
    expect(wb.sheets[1].at(0, 0)!.style.color, 0xFFFFFFFF);
    expect(wb.sheets[1].at(0, 1)!.style.fill, isNotNull);
    expect(wb.sheets[1].at(0, 2)?.style.fill, isNull);
  });

  test('Speichern als Excel und erneutes Öffnen verliert nichts davon', () {
    final first = XlsxImport.parse(base64.decode(_file)).workbook;
    _check(XlsxImport.parse(XlsxExport.build(first)).workbook);
  });

  test('Umbenennen und Zeilen einfügen ziehen fremde Diagramme mit', () {
    final wb = XlsxImport.parse(base64.decode(_file)).workbook;
    expect(wb.renameSheet(1, 'Werte'), isNull);
    expect(wb.sheets[0].charts[0].src, 'Werte');
    wb.insertRows(1, 1, 1);
    final data = buildChartData(wb, 0, wb.sheets[0].charts[0]);
    expect(data.cats, ['', 'Alpha', 'Beta', 'Gamma']);
  });

  test('Matrixrechnung nur in SUMMENPRODUKT', () {
    final wb = Workbook();
    wb.setRaw(0, 0, 0, '2');
    wb.setRaw(0, 0, 1, '3');
    wb.setRaw(0, 1, 0, '=A1:A2*2');
    wb.setRaw(0, 2, 0, '=SUMPRODUCT(A1:A2*2)');
    wb.setRaw(0, 2, 1, '=SUMPRODUCT(--(A1:A2>2))');
    expect(_show(wb, 0, 'B1'), '#WERT!');
    expect(_show(wb, 0, 'C1'), '10');
    expect(_show(wb, 0, 'C2'), '1');
  });
}
