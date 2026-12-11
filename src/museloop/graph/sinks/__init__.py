"""Graph sink seam: ABC, name-keyed registry, and built-in sinks."""

from museloop.graph.sinks.base import (
    GraphSink,
    get_sink,
    list_sinks,
    register_sink,
)

# Import-time registration: importing this package registers the built-in
# sinks ("okf", "obsidian", "graphml") via their @register_sink decorators.
from museloop.graph.sinks.graphml import GraphMLGraphSink
from museloop.graph.sinks.obsidian import ObsidianGraphSink
from museloop.graph.sinks.okf import OkfGraphSink

__all__ = [
    "GraphSink",
    "register_sink",
    "get_sink",
    "list_sinks",
    "OkfGraphSink",
    "ObsidianGraphSink",
    "GraphMLGraphSink",
]
