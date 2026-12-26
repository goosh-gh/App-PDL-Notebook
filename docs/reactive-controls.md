# Reactive controls

Sliders, checkboxes, dropdowns, text boxes and buttons below a cell's output,
which redraw its figure when they change. There is no native GUI toolkit: the
cell declares typed parameters, the browser draws the controls, and each change
comes back to the kernel as an event.

## API (what plotting code writes)

`PDL::Graphics::Cairo::Figure` has methods that pass their arguments on to
`App::PDL::Notebook::Reactive`:

```perl
$fig->param('cutoff', 0.5, min => 0, max => 1);       # slider
$fig->param('logscale', 0, type => 'bool');           # checkbox
$fig->button('recompute', label => 'Recompute');      # button
$fig->on_change(sub {
    my ($name, $value) = @_;                          # what changed, and its new value
    ...                                               # redraw and publish the figure
});
```

`param` returns the current value. When App::PDL::Notebook is not installed,
`param` returns the default, and `button` and `on_change` do nothing, so the same
code runs as a plain script.

The functions of `App::PDL::Notebook::Reactive` can also be called directly
(see its POD, and the slider example in the README).

## Registry (`App::PDL::Notebook::Reactive`)

It does not depend on PDL. It holds the declared parameters (type, value,
bounds), updates a value when an event for it comes in, and runs the registered
closures.

## Messages

```
kernel -> frontend   {"type":"widgets","id":N,"specs":[ {name,type,value,min,max,...}, ... ]}
frontend -> kernel   {"type":"event","control":"cutoff","value":0.7,"id":N}
```

After each cell the kernel sends the descriptors of all declared parameters. On
an `event` it calls `handle_event`, which updates the value and runs only the
closures registered for that parameter's group, and then sends what they have
put in the display queue.

## Closures, not cells

A change runs the registered closures, not the whole cell, so the computation
before the drawing is not repeated for each step of a slider. The browser waits
80 ms after the last movement of a slider before it sends the event; checkboxes,
dropdowns and buttons send it at once, and a text box when Enter is pressed or
the box loses the focus.

## What is where

| piece | home |
|-------|------|
| `$fig->param`, `->button`, `->on_change` | `PDL::Graphics::Cairo::Figure` |
| parameters, closures and event routing | `App::PDL::Notebook::Reactive` |
| `widgets` and `event` messages | `script/pdl-notebook-kernel`, `script/pdl-notebook` |
| drawing of the controls | `public/index.html` |
