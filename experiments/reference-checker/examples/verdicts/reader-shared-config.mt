// Accepted: a service cannot change its shared config.
item Config = structure { limit: int; };
item Service[place] = moving structure { config: *Config -> place; calls: int; };
item call(s: &Service): unit = { s.*.calls = s.*.calls + s.*.config.*.limit; };
val config = Config { limit = 3 };
var service = Service { config = *config, calls = 0 };
val limit = *service.config.*.limit;
call(&service);
call(&service);
val v = limit.*;
