#!/usr/bin/perl
# Task: biz-web - server-rendered customer records web app (paged list, edit form, validated
# urlencoded posts, 303 after a save, 422 with errors).
#
# Third-party variant "web-dancer2": Dancer2 2.3.0 (CPAN). Dancer2 routes compiled to a PSGI app
# and served by Plack's HTTP::Server::PSGI on 127.0.0.1: one process that handles one connection
# at a time, so a handler runs to completion before the next one starts and the in-memory state
# needs no locks. Dancer2 parses query strings and urlencoded bodies (+ -> space, %XX, then
# UTF-8, so length() counts code points; for a repeated key ->get returns the last value),
# encodes text/* bodies as UTF-8 and writes Content-Length. A "before" hook answers HEAD and
# paths with an empty segment or a trailing '/'; an "after_error" hook turns Dancer2's own 404
# page into the spec's plain-text one.
#
# JSON: the customers file is read with JSON::MaybeXS (Cpanel::JSON::XS, both Dancer2
# dependencies). Templates are plain string building with an HTML escaper for & < > " ', as in
# the standard-library row.
use Dancer2;
use HTTP::Server::PSGI;
use JSON::MaybeXS ();
use Plack::Middleware::Head;

die "usage: biz-web.pl port customers.json\n" unless @ARGV == 2;
my ($port, $customers_path) = @ARGV;
use constant PAGE_SIZE => 50;

my %customers;                               # id -> {id, name, email, phone, credit_limit, active, notes}
{
    open(my $in, '<:raw', $customers_path) or die "cannot open $customers_path: $!\n";
    my $text = do { local $/; <$in> };
    close($in);
    for my $c (@{ JSON::MaybeXS::decode_json($text)->{customers} }) {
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

# ---- HTTP (Dancer2).
# Sets the status and type; the route returns the body (Dancer2 encodes text/* to UTF-8).
sub reply {
    my ($code, $type, $body) = @_;
    status $code;
    response->content_type($type);
    return $body;
}
sub html_reply { reply($_[0], 'text/html; charset=utf-8', $_[1]) }
sub not_found { reply(404, 'text/plain', 'Not Found') }

sub customer_id {                            # a decimal id in the path, if that customer exists
    my ($text) = @_;
    return undef unless defined $text && $text =~ /\A[0-9]+\z/;
    my $id = 0 + $text;
    return exists $customers{$id} ? $id : undef;
}

set logger => 'Null';
set no_default_middleware => 1;      # no redirect-body rewriting; HEAD is wrapped below
set charset => 'UTF-8';

# Exact paths: no empty segment, no trailing '/'. The raw path comes from REQUEST_URI.
sub exact_path {
    my ($raw) = split /\?/, request->env->{REQUEST_URI} // '', 2;
    return request->method ne 'HEAD' && ($raw eq '/' || $raw =~ m{\A(?:/[^/]+)+\z});
}
hook before => sub { halt(not_found()) unless exact_path() };
hook after_error => sub {
    my ($res) = @_;
    return unless $res->status == 404;
    $res->content_type('text/plain');
    $res->content('Not Found');
};

get '/' => sub {
    my $page = query_parameters->get('page') // '1';
    return not_found() unless $page =~ /\A[0-9]+\z/ && $page >= 1 && $page <= $pages;
    html_reply(200, list_page(0 + $page));
};

get '/customers/:id/edit' => sub {
    my $id = customer_id(route_parameters->get('id'));
    return not_found() unless defined $id;
    my $saved = (query_parameters->get('saved') // '') eq '1';
    html_reply(200, edit_page($id, $customers{$id}, $saved));
};

post '/customers/:id' => sub {
    my $id = customer_id(route_parameters->get('id'));
    return not_found() unless defined $id;
    my $form = body_parameters;
    my %v = map { $_ => $form->get($_) // '' } qw(name email phone credit_limit notes);
    $v{active} = defined $form->get('active') ? 1 : 0;
    my @errors = validate(@v{qw(name email credit_limit)});
    return html_reply(422, edit_page($id, \%v, 0, @errors)) if @errors;
    $customers{$id} = { %v, id => $id, credit_limit => 0 + $v{credit_limit} };
    response_header Location => "/customers/$id/edit?saved=1";
    reply(303, 'text/plain', '');
};

get '/shutdown' => sub {
    request->env->{'psgix.harakiri.commit'} = 1;   # leave the accept loop after this response
    reply(200, 'text/plain', 'bye');
};

HTTP::Server::PSGI->new(host => '127.0.0.1', port => $port)->run(Plack::Middleware::Head->wrap(to_app));
exit 0;
