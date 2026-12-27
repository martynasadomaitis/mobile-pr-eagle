import 'dart:convert';
import 'dart:typed_data';

// Small PNG images, made up for the demo.

final oldLogo = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAKAAAABQCAMAAACpg44GAAAAP1BMVEVbcIP8/f1RZ3sAAACRn6'
  't5ipm9xs1xd35bcYRYa4RacIQ/f38AAP8A//9Vqqr///8AAAAAAAAAAAAAAAAAAAD8tG9EAAAA'
  'EHRSTlP+//8A////CZ8cZgQBAQMBZ4phoQAAARZJREFUeNrt29sKgzAQBNBN1jQXb///t7Vaqw'
  '0ktKB1CjMPviziISEPgVF0SasaUxCIhBRn0ByZn71XD6J7GidQvwG9ahKwpJm1ANGWb1vEBeg1'
  'CmTiQyjajaC+STh2E3BA3N91lweVFu987E9KKxoFOHHa4oAMDCpeoOMlYQOTBGwgOI9hmGtir/'
  'moec/txXDZxLh1ZJt8dCLempLQoghvFFJIIYUUUkghhRRS+NdCI0VhUxGeB6x8qwwsr+4PfLZw'
  'waKPPvroo48++uijjz76KredLy4g7rwrUpNl87lsskNURscvYZaPRpWXGIY5KvC1FPhiD3w1Cr'
  '5cBl/Pwy84oldE8Uu28DVl/KI3flUe/2cD5N817rqPE18ov+biAAAAAElFTkSuQmCC',
);

final newLogo = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAPAAAAB4CAMAAAD7aI8VAAAAP1BMVEUWMU39/f3+2Yr+wy0AAg'
  'LvuC9gZVmjiTqjl3GjrbgTJ04WMkwDIT5ygpPPuX4XMk0AAAAAAAAAAAAAAAAAAABGsJe1AAAA'
  'EHRSTlP+////AP//////GmL///+XeSbSmgAAAWxJREFUeNrt3V1vgzAMhWF3BdrG2/z//+1ggn'
  '5kydXUivq85wYuIqRHThASkm1DneJhSRJe/vDs8b64Jctitg54KGEJE6VZ4fnGLWn80blec5b3'
  'WmSrK1wsdUpdYbfk8Xuw5fcuYtvAln0/b7vatgpLeNdzvHxsDKEBjuH3I0TiAN+Oscls6HVTz+'
  'DQAYfMG/r+Te1K4PkUSxV4LrEe2LXAbqEFFuMSQgghhLxNLod2LtW680c752rd6Tg2c0osbiez'
  'eGx4R8SIESNGjBgxYsSIESNGjBgxYsSIESNGjBgx4hf8hdET7+e/06d1wIdq4dQB1w+cOiUed+'
  'L9+qf3Gy9evHjx4sWLFy9evHjx4sWLFy9evHjx4sWLF28mr73Ge9yN16ZOnr2OEEIIIeQ9ItdA'
  'TK5FHF0Ps4PlGnnqtWqVa8Yr125ZsKG2WMt0vab4gmMP1AZb6I0uURxOozd+SG3AlN4IMckhcQ'
  'pjAH8AF2M52L3TIcwAAAAASUVORK5CYII=',
);

final oldBanner = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAWgAAABaCAMAAACi/jz1AAAAP1BMVEWlbVvDj3p5Oi3ouaDltp'
  '3vwaiTWEjZqJGCRTeveGXMmYN+QDK9iHTFkXyLTkCfZVQAAAAAAAAAAAAAAAAAAADaFLvjAAAA'
  'EHRSTlP/////////////////////zSGylAAAAjlJREFUeNrtm9tugzAQBQnrC3ZC+v9/W0xatW'
  'pYe5eqrSrNecnTHKFxMAbMNJNfyYQCRCOaIBrRiCaIRjRBNKIRTRCNaIJoRCOaIBrRBNGIRjRB'
  'NKLJj4hetpyph3OITmWtOYRQa0lXx0HAeUQvJUuMsmf7zbe7cajhXKJLiBJaJOy/EuVmOVfgXK'
  'JTbnXyKa0yDKcbOJ/oIl/qHp0S18Fww7lE3+JB3T56MfeOA84neusTJVvjFc7HqaKL3tcaK5yP'
  '00Qn6fS1xgLn4VTRuV+4JcE5OE109wTpnCRw2uRxLHoZDVtbzSQ4K6eKHg6cMnRw6l96UmYiS+'
  '5wRk4TnWR8ihxdYOH0hcd0cuZohSucjVNFr5ZCkQxn41TR1VYYFjgTp4lebHP+00IGrrPAm86t'
  'oo8PBA7R/1p0THAWTr8YZjk36cP5LobWq+vTU264Y+67NywVzv6wg1vwv7wFv1oWjAcXVzj9Oe'
  'nkfQH50ZfhrJwq+m45QyY4K6e/yhoOnTJwcMofWhM9XJuH+AJn5/S34FMcvFa/wHk4fQNN99lr'
  'EHVLDpx3S1jubH2SkOB8XGeTo9rYPQ44t+hrjUd3Qm3TZO844Nz7o+ciTztU247ry+iLDTin6D'
  'lV2T8heC9rdfllHgbOKfpRGd+6ZGvPxu/l4Jyit9vOsuZ96EKuJc3mwDlFt+l/SVsWz0d4cGdE'
  'k+8H0YhGNEE0ohGNAkQjmiAa0YgmiEY0QTSiEU0QjWiCaEQjmiAa0cSZV0uOMLQuWqV5AAAAAE'
  'lFTkSuQmCC',
);

/// Files that no pull request changes, by path. Documents show them.
final unchangedFiles = <String, Uint8List>{
  'docs/images/delivery.svg': utf8.encode(_delivery),
};

const _delivery = '''
<svg xmlns="http://www.w3.org/2000/svg" width="320" height="96" viewBox="0 0 320 96">
  <rect x="4" y="20" width="92" height="56" rx="10" fill="#163a4c"/>
  <path d="M28 40h44M28 56h28" stroke="#fdfdfd" stroke-width="6" stroke-linecap="round"/>
  <path d="M108 48h92" stroke="#5b7083" stroke-width="5" stroke-dasharray="10 8"/>
  <path d="M196 34l20 14-20 14z" fill="#5b7083"/>
  <circle cx="270" cy="48" r="36" fill="#ffc32d"/>
  <path d="M254 49l12 12 22-26" fill="none" stroke="#163a4c" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/>
</svg>
''';
