item { printInt } = import "builtin";
item { average } = import "statistics.mt";

item main(): unit = printInt(average([]));
