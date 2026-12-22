# What the game builds on, for showing it in the credits
module Credits
  # Research that calculations in the simulation are based on. Comments there
  # refer to it by authors and year.
  RESEARCH = [
    {
      authors: 'Wouter G. van Toll, Atlas F. Cook IV, Roland Geraerts', year: 2012,
      title: 'Real-Time Density-Based Crowd Simulation',
      published_in: 'Computer Animation and Virtual Worlds 23(1), 59-69',
      url: 'https://doi.org/10.1002/cav.1424',
      used_for: 'People only know about jams close to them'
    },
    {
      authors: 'Armel Ulrich Kemloh Wagoum, Armin Seyfried, Stefan Holl', year: 2011,
      title: 'Modelling dynamic route choice of pedestrians to assess the criticality of building evacuation',
      published_in: 'arXiv:1103.4080',
      url: 'https://arxiv.org/abs/1103.4080',
      used_for: 'Walking speeds, patience in a jam, and judging a queue by how fast it moves'
    },
    {
      authors: 'Luca Crociani, Daichi Yanagisawa, Giuseppe Vizzari, Katsuhiro Nishinari, Stefania Bandini', year: 2016,
      title: 'Avoid or Follow? Modelling Route Choice Based on Experimental Empirical Evidences',
      published_in: 'Pedestrian and Evacuation Dynamics 2016, arXiv:1610.07901',
      url: 'https://arxiv.org/abs/1610.07901',
      used_for: 'People follow others who take another way'
    },
    {
      authors: 'Mehdi Moussaïd, Dirk Helbing, Guy Theraulaz', year: 2011,
      title: 'How simple rules determine pedestrian behavior and crowd disasters',
      published_in: 'Proceedings of the National Academy of Sciences 108(17), 6884-6888',
      url: 'https://doi.org/10.1073/pnas.1016507108',
      used_for: 'People look ahead, walk around others and slow down in time'
    }
  ].freeze
end
