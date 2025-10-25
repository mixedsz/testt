CREATE TABLE IF NOT EXISTS `chopshops` (
  `id` int(11) NOT NULL AUTO_INCREMENT,
  `name` varchar(100) NOT NULL,
  `owner` varchar(100) DEFAULT NULL,
  `price` int(11) NOT NULL DEFAULT 50000,
  `cooldown` int(11) NOT NULL DEFAULT 30,
  `blip_sprite` int(11) NOT NULL DEFAULT 525,
  `blip_color` int(11) NOT NULL DEFAULT 42,
  `blip_scale` float NOT NULL DEFAULT 1.0,
  `boss_coords` longtext NOT NULL,
  `chop_coords` longtext NOT NULL,
  `created_at` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

