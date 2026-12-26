package App::PDL::Notebook::Reactive;
use strict;
use warnings;
use Scalar::Util ();

# ===========================================================================
# The generic side of the "drop Prima/Tk, use a typed parameter channel"
# design (docs/reactive-controls.md).
#
# This module owns the TRANSPORT and REGISTRY only:
#   * declared parameters (type, value, bounds)  -> widget descriptors
#   * inbound {control,value} events             -> value updates + re-runs
#
# It is deliberately PDL-agnostic. The ergonomic, piddle-aware sugar
#   ( $fig->param('cutoff', 0.5, min=>0, max=>1); $fig->on_change(sub{...}); )
# is in PDL::Graphics::Cairo and drives this registry.
#
# script/pdl-notebook-kernel sends descriptors() to the frontend after each
# cell, and calls handle_event() for each event that comes back.
# ===========================================================================

# name => { type, value, label, group, min, max, step, options }
our %PARAM;
# group => [ coderef, ... ]   re-run at CLOSURE granularity, never whole cells
our %HANDLER;
# emission order, so descriptors render in declaration order
our @ORDER;

sub reset {
    %PARAM = ();
    %HANDLER = ();
    @ORDER = ();
    return;
}

# declare/replace a parameter; returns its current value
#   param('cutoff', 0.5, type=>'number', min=>0, max=>1, step=>0.01, group=>'g1')
#   param('logscale', 0, type=>'bool')
#   param('mode', 'a', type=>'enum', options=>['a','b','c'])
sub param {
    my ($name, $default, %opt) = @_;
    if (!exists $PARAM{$name}) {
        push @ORDER, $name;
        $PARAM{$name} = { value => $default, %opt, type => ($opt{type} // 'number') };
    }
    return $PARAM{$name}{value};
}

sub value { exists $PARAM{$_[0]} ? $PARAM{$_[0]}{value} : undef }

# set_value: overwrite a param value without firing callbacks
# Used internally (e.g. _key handler updates _pos before calling $render)
sub set_value {
    my ($name, $val) = @_;
    return unless exists $PARAM{$name};
    $PARAM{$name}{value} = $val unless $PARAM{$name}{type} eq 'button';
    return;
}

# a button is just an event-typed param with no persistent value
sub button {
    my ($name, %opt) = @_;
    push @ORDER, $name unless exists $PARAM{$name};
    $PARAM{$name} = { %opt, type => 'button' };
    return;
}

# register a closure to re-run when any param in $group changes
sub on_change {
    my ($cb, $group) = @_;
    $group //= '_default';
    push @{ $HANDLER{$group} }, $cb;
    return;
}

# widget descriptors to ship to the frontend alongside the figure output
sub descriptors {
    return [ map { { name => $_, %{ $PARAM{$_} } } } @ORDER ];
}

# handle one inbound control event: update the value, re-run affected closures
sub handle_event {
    my ($name, $val) = @_;
    # _key is a synthetic event (ArrowLeft/Right) — not declared as a param,
    # but we route it to the '_key' handler group so cells can listen with:
    #   on_change(sub{ ... }, '_key');
    if ($name eq '_key') {
        $_->($name, $val) for @{ $HANDLER{_key} // [] };
        return;
    }
    return unless exists $PARAM{$name};
    $PARAM{$name}{value} = $val unless $PARAM{$name}{type} eq 'button';
    my $group = $PARAM{$name}{group} // '_default';
    $_->($name, $val) for @{ $HANDLER{$group} // [] };
    return;
}

1;

__END__

=head1 NAME

App::PDL::Notebook::Reactive - parameters with controls in the notebook, and closures to run when they change

=head1 SYNOPSIS

  use App::PDL::Notebook::Reactive;

  App::PDL::Notebook::Reactive::reset();
  App::PDL::Notebook::Reactive::param('freq', 1.0, min => 0.1, max => 5.0, step => 0.1);
  App::PDL::Notebook::Reactive::on_change(sub {
      my ($name, $value) = @_;
      print "$name is now $value\n";
  });

=head1 DESCRIPTION

A cell declares parameters; the browser draws a control for each of them below the output of the
cell, and a change of a control updates the value and runs the registered closures, not the whole
cell. C<param>, C<button> and C<on_change> are also methods of the figures of
PDL::Graphics::Cairo. Nothing is exported.

=head1 FUNCTIONS

=head2 param

=for ref

Declare a parameter with a control in the notebook, and return its current value.

  my $f = App::PDL::Notebook::Reactive::param('freq', 1.0, min => 0.1, max => 5.0, step => 0.1);
  my $m = App::PDL::Notebook::Reactive::param('mode', 'a', type => 'enum', options => ['a', 'b']);

A parameter that is already declared is left as it is, and its current value is returned; L</reset>
removes all of them. The options are:

  type         'number' (default, a slider), 'bool' (a checkbox), 'enum' (a dropdown)
               or 'text' (a text box)
  min, max     range of a slider (default 0 and 1)
  step         step of a slider (default 0.01)
  options      array ref of the choices of a dropdown
  placeholder  text shown in an empty text box
  label        text beside the control (default: the name)
  group        the closures to run, see on_change

=head2 value

=for ref

The current value of a parameter; C<undef> when it is not declared.

  my $f = App::PDL::Notebook::Reactive::value('freq');

=head2 set_value

=for ref

Change the value of a parameter without running the closures.

  App::PDL::Notebook::Reactive::set_value('freq', 2);

Nothing happens for a button, or for a name that is not declared.

=head2 button

=for ref

Declare a button in the notebook, which runs the closures of its group when it is pressed.

  App::PDL::Notebook::Reactive::button('redraw', label => 'Redraw', group => 'plot');

A button has no value.

=head2 on_change

=for ref

Register a closure to run when a parameter of the group changes or a button of it is pressed.

  App::PDL::Notebook::Reactive::on_change(sub { my ($name, $value) = @_; ... });
  App::PDL::Notebook::Reactive::on_change(sub { ... }, 'plot');

Without a group, it is run for the parameters and buttons declared without one. The group C<_key>
gets the left and right arrow keys, with the name C<_key> and the value C<prev> or C<next>.

=head2 reset

=for ref

Remove all parameters, buttons and closures.

  App::PDL::Notebook::Reactive::reset();

=head2 descriptors

=for ref

The declared parameters and buttons, in the order of their declaration, as an array ref of hash refs.

  my $specs = App::PDL::Notebook::Reactive::descriptors();

The kernel sends them to the browser after each cell.

=head2 handle_event

=for ref

Set the value of a parameter and run the closures of its group.

  App::PDL::Notebook::Reactive::handle_event('freq', 2.5);

The kernel calls it for each event from the browser. A name that is not declared is ignored.

=cut
