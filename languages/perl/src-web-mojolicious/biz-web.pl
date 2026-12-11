#!/usr/bin/perl
# Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
# urlencoded posts, 303 after a save, 422 with errors).
#
# Third-party variant "web-mojolicious": Mojolicious 9.55 (CPAN). Mojolicious::Lite routes on a
# Mojo::Server::Daemon bound to 127.0.0.1: one process and Mojo's non-blocking event loop, so a
# handler runs to completion before the next one starts and the in-memory state needs no locks.
# Mojo parses requests, query strings and urlencoded bodies (+ -> space, %XX, then UTF-8; for a
# repeated key ->param returns the last value), and writes Content-Length. Unknown paths and
# methods fall through to a catch-all route that answers the spec's plain-text 404.
#
# JSON: the customers file is read with Mojo::JSON (Mojolicious' own decoder; it returns
# character strings, so length() counts code points for the name rule). Templates are plain
# string building with an HTML escaper for & < > " ', as in the standard-library row.
use strict;
use warnings;
use Encode ();
use Mojolicious::Lite;
use Mojo::Server::Daemon;
use Mojo::JSON qw(decode_json);

die "usage: biz-web.pl port customers.json\n" unless @ARGV == 2;
my ($port, $path) = @ARGV;
use constant PAGE_SIZE => 50;

my %customers;                               # id -> {id, name, email, phone, credit_limit, active, notes}
{
    open(my $in, '<:raw', $path) or die "cannot open $path: $!\n";
    my $text = do { local $/; <$in> };
    close($in);
    for my $c (@{ decode_json($text)->{customers} }) {
        $c->{active} = $c->{active} ? 1 : 0;
        $customers{ $c->{id} } = $c;
    }
}
my @ids = sort { $a <=> $b } keys %customers;
my $pages = int((@ids + PAGE_SIZE - 1) / PAGE_SIZE);

# ---- Pages.
my %MESSAGES = (
    name         => 'Name must be 1 to 100 characters.',
    email        => 'Email must look like name@example.com.',
    credit_limit => 'Credit limit must be a whole number from 0 to 1000000.',
);

sub esc {
    my ($s) = @_;
    $s =~ s/&/&amp;/g;
    $s =~ s/</&lt;/g;
    $s =~ s/>/&gt;/g;
    $s =~ s/"/&quot;/g;
    $s =~ s/'/&#39;/g;
    return $s;
}

# The shared rules of biz-desktop and biz-web; returns the failing fields in order.
sub validate {
    my ($name, $email, $credit) = @_;
    my @errors;
    push @errors, 'name' unless length($name) >= 1 && length($name) <= 100;     # code points
    my $at = index($email, '@');
    my $domain = $at < 0 ? '' : substr($email, $at + 1);
    push @errors, 'email'
        unless ($email =~ tr/@//) == 1 && $at >= 1 && length($domain) >= 3 && index(substr($domain, 1, -1), '.') >= 0;
    push @errors, 'credit_limit' unless $credit =~ /\A[0-9]{1,7}\z/ && $credit <= 1_000_000;
    return @errors;
}

sub list_page {
    my ($page) = @_;
    my @rows;
    my $last = $page * PAGE_SIZE < @ids ? $page * PAGE_SIZE : scalar @ids;
    for my $id (@ids[($page - 1) * PAGE_SIZE .. $last - 1]) {
        my $c = $customers{$id};
        push @rows, qq(<tr data-id="$id"><td data-field="name">) . esc($c->{name}) . '</td>'
            . '<td data-field="email">' . esc($c->{email}) . '</td>'
            . qq(<td data-field="credit_limit">$c->{credit_limit}</td>)
            . '<td data-field="active">' . ($c->{active} ? 'yes' : 'no') . '</td>'
            . qq(<td><a href="/customers/$id/edit">Edit</a></td></tr>);
    }
    my @nav;
    push @nav, '<a href="/?page=' . ($page - 1) . '">Previous</a>' if $page > 1;
    push @nav, '<a href="/?page=' . ($page + 1) . '">Next</a>' if $page < $pages;
    return qq(<!DOCTYPE html>\n<html><head><meta charset="utf-8"><title>Customers</title></head><body>\n)
        . qq(<h1>Customers</h1>\n)
        . qq(<table data-page="$page" data-pages="$pages" data-total=") . scalar(@ids) . qq(">\n)
        . qq(<tr><th>Name</th><th>Email</th><th>Credit limit</th><th>Active</th><th></th></tr>\n)
        . join("\n", @rows) . "\n</table>\n<p>" . join(' ', @nav) . "</p>\n</body></html>\n";
}

# $v holds the six form values: text, and a flag for active.
sub edit_page {
    my ($id, $v, $saved, @errors) = @_;
    my $html = qq(<!DOCTYPE html>\n<html><head><meta charset="utf-8"><title>Edit customer $id</title></head><body>\n)
        . qq(<h1>Customer $id</h1>\n);
    $html .= qq(<p data-saved="1">Saved</p>\n) if $saved;
    if (@errors) {
        $html .= '<ul data-errors="' . scalar(@errors) . qq(">\n)
            . join("\n", map { qq(<li data-error="$_">$MESSAGES{$_}</li>) } @errors) . "\n</ul>\n";
    }
    my $checked = $v->{active} ? ' checked' : '';
    $html .= qq(<form method="post" action="/customers/$id">\n)
        . '<label>Name <input type="text" name="name" value="' . esc($v->{name}) . qq("></label><br>\n)
        . '<label>Email <input type="text" name="email" value="' . esc($v->{email}) . qq("></label><br>\n)
        . '<label>Phone <input type="text" name="phone" value="' . esc($v->{phone}) . qq("></label><br>\n)
        . '<label>Credit limit <input type="text" name="credit_limit" value="' . esc($v->{credit_limit}) . qq("></label><br>\n)
        . qq(<label><input type="checkbox" name="active" value="1"$checked> Active</label><br>\n)
        . '<label>Notes <textarea name="notes">' . esc($v->{notes}) . qq(</textarea></label><br>\n)
        . qq(<button type="submit">Save</button>\n</form>\n)
        . qq(<p><a href="/">Back to the list</a></p>\n</body></html>\n);
    return $html;
}

# ---- HTTP (Mojolicious).
sub reply {
    my ($c, $status, $type, $body) = @_;
    $c->res->headers->content_type($type);
    $c->render(data => $body, status => $status);
}
sub html { reply($_[0], $_[1], 'text/html; charset=utf-8', Encode::encode('UTF-8', $_[2])) }
sub not_found { reply($_[0], 404, 'text/plain', 'Not Found') }

sub customer_id {                            # a decimal id in the path, if that customer exists
    my ($text) = @_;
    return undef unless defined $text && $text =~ /\A[0-9]+\z/;
    my $id = 0 + $text;
    return exists $customers{$id} ? $id : undef;
}

app->mode('production');
app->log->level('fatal');
# Mojo's router collapses empty segments and ignores a trailing '/', but the spec matches paths
# exactly: such paths are answered here, before routing.
hook before_routes => sub {
    my $c = shift;
    my $raw = $c->req->url->path->to_string;
    not_found($c) unless $raw eq '/' || $raw =~ m{\A(?:/[^/]+)+\z};
};

get '/' => sub {
    my $c = shift;
    my $page = $c->req->query_params->param('page') // '1';
    return not_found($c) unless $page =~ /\A[0-9]+\z/ && $page >= 1 && $page <= $pages;
    html($c, 200, list_page(0 + $page));
};

get '/customers/:id/edit' => sub {
    my $c = shift;
    my $id = customer_id($c->stash('id'));
    return not_found($c) unless defined $id;
    my $saved = ($c->req->query_params->param('saved') // '') eq '1';
    html($c, 200, edit_page($id, $customers{$id}, $saved));
};

post '/customers/:id' => sub {
    my $c = shift;
    my $id = customer_id($c->stash('id'));
    return not_found($c) unless defined $id;
    my $form = $c->req->body_params;
    my %v = map { $_ => $form->param($_) // '' } qw(name email phone credit_limit notes);
    $v{active} = defined $form->param('active') ? 1 : 0;
    my @errors = validate(@v{qw(name email credit_limit)});
    return html($c, 422, edit_page($id, \%v, 0, @errors)) if @errors;
    $customers{$id} = { %v, id => $id, credit_limit => 0 + $v{credit_limit} };
    $c->res->headers->location("/customers/$id/edit?saved=1");
    $c->render(data => '', status => 303);
};

get '/shutdown' => sub {
    my $c = shift;
    $c->on(finish => sub { Mojo::IOLoop->stop });
    reply($c, 200, 'text/plain', 'bye');
};

any '/*rest' => { rest => '' } => sub { not_found(shift) };

my $daemon = Mojo::Server::Daemon->new(app => app, listen => ["http://127.0.0.1:$port"], silent => 1);
$daemon->start;
Mojo::IOLoop->start;
exit 0;
