package App::PDL::Notebook::Display;
use strict;
use warnings;
use MIME::Base64 ();
use Scalar::Util ();

# ---------------------------------------------------------------------------
# Per-cell rich-output queue + repr() dispatch.
#
# This is the lightweight equivalent of matplotlib's "pyplot collects the
# figures created during the cell, then the inline backend flushes them".
# Anything that wants a picture / table / html in a cell's output pushes a
# {mime,data} record here; the kernel drains @QUEUE after each cell.
#
# NOTE: rendering a piddle to bytes is NOT done here -- that is Cairo's job.
# PDL::Graphics::Cairo::Backend::Inline produces the bytes and calls the
# publish_* helpers below via the publisher callback (see App::PDL::Notebook).
# ---------------------------------------------------------------------------

our @QUEUE;

sub reset_queue { @QUEUE = (); return }

sub publish {
    my ($mime, $data) = @_;
    push @QUEUE, { mime => $mime, data => $data };
    return;
}

sub publish_png  { publish('image/png',     MIME::Base64::encode_base64($_[0], '')) }
sub publish_svg  { publish('image/svg+xml', $_[0]) }   # raw svg text passes through
sub publish_html { publish('text/html',     $_[0]) }
sub publish_text { publish('text/plain',    $_[0]) }

# ---------------------------------------------------------------------------
# repr(): turn a cell's last-expression value into a (mime, data) pair.
# Dispatch mirrors Jupyter's _repr_*_ protocol as a duck-typed method check.
# ---------------------------------------------------------------------------

sub repr {
    my ($v) = @_;
    return unless defined $v;

    if (Scalar::Util::blessed($v)) {
        if ($v->can('to_inline')) {
            my ($mime, $data) = $v->to_inline;
            $data = MIME::Base64::encode_base64($data, '') if $mime eq 'image/png';
            return ($mime, $data);
        }
        return ('image/svg+xml', $v->to_svg)  if $v->can('to_svg');
        return ('image/png', MIME::Base64::encode_base64($v->to_png, ''))
                                               if $v->can('to_png');
        return ('text/html', $v->to_html)      if $v->can('to_html');
        return ('text/plain', _pdl_repr($v))   if $v->isa('PDL');
    }
    return ('text/plain', "$v");
}

# A piddle can be huge, so never dump a large one as text: show shape/type (and
# a small data block only when it is small enough to be useful). The visual
# "big array as a heatmap" path is handled by the Cairo to_png/to_svg branch
# above -- this is just the fallback.
sub _pdl_repr {
    my ($p) = @_;
    my $head = eval { $p->info('%C: %T %D') } // "$p";
    my $n    = eval { $p->nelem } // 0;
    return $head if $n == 0 || $n > 200;
    return "$head\n$p";
}

1;

__END__

=head1 NAME

App::PDL::Notebook::Display - put figures, HTML and text into the output of a notebook cell

=head1 SYNOPSIS

  use App::PDL::Notebook::Display;

  App::PDL::Notebook::Display::publish_svg($fig->to_svg);       # a figure of PDL::Graphics::Cairo
  App::PDL::Notebook::Display::publish_html('<b>done</b>');

=head1 DESCRIPTION

The functions C<publish...> add an item to a queue. The kernel sends the queue to the browser when
the cell, or the closures run for a control (L<App::PDL::Notebook::Reactive>), have finished. The
value of the last expression of a cell is shown without them, see L</repr>. Nothing is exported.

=head1 FUNCTIONS

=head2 publish

=for ref

Add an item of the given MIME type to the output of the cell.

  App::PDL::Notebook::Display::publish('image/svg+xml', $svg);
  App::PDL::Notebook::Display::publish('text/html', $html);

The browser shows C<image/svg+xml>, C<image/png> and C<text/html>, and anything else as plain text.
The data are sent as they are, so a PNG must be base64 text here; L</publish_png> takes the bytes.

=head2 publish_png

=for ref

Add a PNG image, given as the bytes of the file, to the output of the cell.

  App::PDL::Notebook::Display::publish_png($fig->to_png);

=head2 publish_svg

=for ref

Add an SVG image, given as text, to the output of the cell.

  App::PDL::Notebook::Display::publish_svg($fig->to_svg);

=head2 publish_html

=for ref

Add HTML to the output of the cell.

  App::PDL::Notebook::Display::publish_html('<table>...</table>');

=head2 publish_text

=for ref

Add plain text to the output of the cell.

  App::PDL::Notebook::Display::publish_text("done\n");

=head2 repr

=for ref

The MIME type and the data with which the notebook shows a value.

  my ($mime, $data) = App::PDL::Notebook::Display::repr($value);

The kernel calls it for the last expression of a cell. An object is shown by the first of its
methods C<to_inline>, C<to_svg>, C<to_png> and C<to_html> that exists. An ndarray without them is
shown as its type and dims, followed by its values when it has at most 200 elements. Anything else
is shown as a string. Returns nothing for C<undef>.

=head2 reset_queue

=for ref

Empty the queue of items to show.

  App::PDL::Notebook::Display::reset_queue();

The kernel calls it before each cell and after the closures run for a control.

=cut
