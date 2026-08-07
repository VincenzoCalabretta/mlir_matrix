#pragma once

#include "mlir/IR/Dialect.h"
#include "mlir/IR/Builders.h"
#include "mlir/IR/OpDefinition.h"
#include "mlir/IR/OpImplementation.h"
#include "mlir/Interfaces/SideEffectInterfaces.h"

#include "mmaccel/IR/MMAccelDialect.h.inc"

#define GET_OP_CLASSES
#include "mmaccel/IR/MMAccelOps.h.inc"
