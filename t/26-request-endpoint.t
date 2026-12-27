#!/usr/bin/env perl

# Which URL does each request use? Self-contained: needs no Botocore
# checkout, generated classes, credentials or network.

use strict;
use warnings;

use Test::More;

use Amazon::API;
use Amazon::API::EndpointResolver;

{
  no warnings qw(redefine once);

  *Amazon::API::EndpointResolver::_load_partitions = sub { return { partitions => [] }; };
}

{

  package Local::Credentials;

  sub new                       { return bless {}, shift; }
  sub get_token                 { return; }
  sub get_aws_access_key_id     { return 'test'; }
  sub get_aws_secret_access_key { return 'test'; }
}

########################################################################
sub is_set {
########################################################################
  my ($name) = @_;

  return { fn => 'isSet', argv => [ { ref => $name } ] };
}

########################################################################
sub equals {
########################################################################
  my ( $name, $value ) = @_;

  return { fn => 'stringEquals', argv => [ { ref => $name }, $value ] };
}

########################################################################
sub endpoint {
########################################################################
  my ( $url, @conditions ) = @_;

  return {
    type       => 'endpoint',
    conditions => \@conditions,
    endpoint   => { url => $url, properties => {}, headers => {} },
  };
}

########################################################################
sub client {
########################################################################
  my ( $kind, %options ) = @_;

  my %parameters = (
    Region   => { type => 'string', required => 1 },
    Endpoint => { type => 'string' },
  );

  my @custom = endpoint( { ref => 'Endpoint' }, is_set('Endpoint') );

  if ( delete $options{ignores_endpoint} ) {
    @custom = ();
  }

  my ( @rules, %operations );

  if ( $kind eq 'deferred' ) {
    $parameters{ServiceType} = { type => 'string', required => 1 };

    @rules = (
      @custom,
      endpoint( 'https://one.example.com', equals( 'ServiceType', 'ONE' ) ),
      endpoint( 'https://two.example.com', equals( 'ServiceType', 'TWO' ) ),
    );

    %operations = (
      One     => { staticContextParams => { ServiceType => { value => 'ONE' } } },
      Two     => { staticContextParams => { ServiceType => { value => 'TWO' } } },
      Missing => {},
    );
  }
  else {
    $parameters{EndpointId} = { type => 'string' };

    @rules = (
      @custom,
      { type       => 'error',
        conditions => [ is_set('EndpointId'), equals( 'EndpointId', 'bad' ) ],
        error      => 'bad endpoint id',
      },
      endpoint( 'https://{EndpointId}.example.com', is_set('EndpointId') ),
      endpoint('https://{Region}.example.com'),
    );

    %operations = (
      Plain   => {},
      Special => { staticContextParams => { EndpointId => { value => 'special' } } },
      Bad     => { staticContextParams => { EndpointId => { value => 'bad' } } },
    );
  }

  if ( delete $options{no_endpoint_parameter} ) {
    delete $parameters{Endpoint};
    shift @rules;
  }

  foreach my $operation ( values %operations ) {
    $operation->{http} = { method => 'POST', requestUri => q{/} };
  }

  return Amazon::API->new(
    service             => 'test',
    region              => 'us-east-1',
    credentials         => Local::Credentials->new,
    no_logger           => 1,
    botocore_metadata   => { protocol => 'json', jsonVersion => '1.1' },
    botocore_operations => \%operations,
    botocore_shapes     => {},
    endpoint_rule_set   => { version => '1.0', parameters => \%parameters, rules => \@rules },
    %options,
  );
}

########################################################################
sub url_for {
########################################################################
  my ( $client, $action ) = @_;

  $client->set_action($action);
  $client->init_botocore_request( {} );

  return $client->get_url;
}

########################################################################
subtest 'deferred client' => sub {
########################################################################
  my $client = client('deferred');

  is( $client->get_url,             undef,                     'no URL until the operation is known' );
  is( url_for( $client, 'One' ),    'https://one.example.com', 'first operation' );
  is( url_for( $client, 'Two' ),    'https://two.example.com', 'second operation' );
  ok( !eval { url_for( $client, 'Missing' ); 1; }, 'operation without the required parameter fails' );
  is( $client->get_url,          undef,                     '...and leaves no URL behind' );
  is( url_for( $client, 'One' ), 'https://one.example.com', '...and the next operation works' );
};

########################################################################
subtest 'one operation does not affect the next' => sub {
########################################################################
  my $client = client('ordinary');

  is( $client->get_url,              'https://us-east-1.example.com', 'resolved by new()' );
  is( url_for( $client, 'Special' ), 'https://special.example.com',   'operation with its own endpoint' );
  is( url_for( $client, 'Plain' ),   'https://us-east-1.example.com', 'back to the client endpoint' );

  ok( !eval { url_for( $client, 'Bad' ); 1; }, 'rule set error' );
  is( url_for( $client, 'Plain' ), 'https://us-east-1.example.com', '...does not break the next operation' );
};

########################################################################
subtest 'changing the region after new() keeps the client endpoint' => sub {
########################################################################
  my $client = client( 'ordinary', region => 'cn-north-1' );

  # generated classes for global services do this
  $client->set_region('us-east-1');

  is( url_for( $client, 'Plain' ), 'https://cn-north-1.example.com' );
};

########################################################################
subtest 'custom URL is never replaced' => sub {
########################################################################
  my $local = 'http://localhost:8000';

  foreach my $test ( [ deferred => qw(One Two One) ], [ ordinary => qw(Plain Special Plain Special) ] ) {
    my ( $kind, @actions ) = @{$test};

    my $client = client( $kind, url => $local );
    is( url_for( $client, $_ ), $local, "$kind: url passed to new(), $_" ) for @actions;

    $client = client($kind);
    url_for( $client, $actions[1] );
    $client->set_url($local);
    is( url_for( $client, $_ ), $local, "$kind: set_url() after a request, $_" ) for @actions;

    $client = client( $kind, localstack => 1 );
    is( url_for( $client, $_ ), 'http://localhost:4566', "$kind: localstack, $_" ) for @actions;
  }

  my $client = client( 'ordinary', url => $local, no_endpoint_parameter => 1 );
  is( url_for( $client, 'Special' ), $local, 'rule set without an Endpoint parameter' );

  $client = client( 'ordinary', url => $local, ignores_endpoint => 1 );
  is( url_for( $client, 'Special' ), $local, 'rule set that ignores Endpoint' );
};

done_testing;

1;
