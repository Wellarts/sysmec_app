/// Marcas mais comuns no Brasil por tipo de veículo. A última opção é sempre
/// "Outros" (o usuário digita a marca).
const marcaOutros = 'Outros';

const _carros = [
  'Audi', 'BMW', 'BYD', 'Caoa Chery', 'Chevrolet', 'Citroën', 'Fiat', 'Ford',
  'GWM', 'Honda', 'Hyundai', 'JAC', 'Jeep', 'Kia', 'Land Rover', 'Lexus',
  'Mercedes-Benz', 'Mini', 'Mitsubishi', 'Nissan', 'Peugeot', 'Porsche', 'Ram',
  'Renault', 'Subaru', 'Suzuki', 'Toyota', 'Volkswagen', 'Volvo',
];

const _motos = [
  'Aprilia', 'Avelloz', 'Bajaj', 'Benelli', 'BMW', 'CFMoto', 'Dafra', 'Ducati',
  'Haojue', 'Harley-Davidson', 'Honda', 'Husqvarna', 'Kasinski', 'Kawasaki',
  'KTM', 'Piaggio', 'Royal Enfield', 'Shineray', 'Suzuki', 'Triumph', 'Vespa',
  'Yamaha',
];

const _bicicletas = [
  'Absolute', 'Athor', 'Bianchi', 'Caloi', 'Cannondale', 'Cube', 'Giant', 'GTS',
  'Groove', 'Houston', 'Merida', 'Monark', 'Oggi', 'Scott', 'Sense', 'Soul',
  'Specialized', 'Trek',
];

const _eletricos = [
  'Audi', 'BMW', 'BYD', 'Caoa Chery', 'Chevrolet', 'Fiat', 'GWM', 'Hyundai',
  'JAC', 'Kia', 'Mercedes-Benz', 'Nissan', 'Peugeot', 'Porsche', 'Renault',
  'Riva', 'Shineray', 'Tesla', 'Volkswagen', 'Volvo', 'Voltz', 'Yadea',
  'Zeekr',
];

/// Marcas do tipo ('carro', 'moto', 'bicicleta' ou 'eletrico') + "Outros".
List<String> marcasDoTipo(String tipo) {
  final base = switch (tipo) {
    'moto' => _motos,
    'bicicleta' => _bicicletas,
    'eletrico' => _eletricos,
    _ => _carros,
  };
  return [...base, marcaOutros];
}

const corOutra = 'Outra';

const coresVeiculo = [
  'Amarelo', 'Azul', 'Bege', 'Branco', 'Cinza', 'Dourado', 'Laranja', 'Marrom',
  'Prata', 'Preto', 'Rosa', 'Roxo', 'Verde', 'Vermelho', 'Vinho', corOutra,
];
